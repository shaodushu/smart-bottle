// smart-bottle-s3 — OV2640 over WiFi for Mac-side posture inference.
//
// The board is an ESP32-S3-N16R8-CAM (16 MB flash, 8 MB PSRAM) with the OV2640
// FPC cable plugged in. This firmware only serves JPEG frames:
//
//   GET /jpg     one frame, image/jpeg
//   GET /stream  multipart/x-mixed-replace MJPEG (what tools/posture_lab reads)
//   GET /status  JSON with wifi/psram/frames/fps
//   GET /weight  HX711 raw/grams (DT=GPIO1, SCK=GPIO2)
//   GET /tds     ADS1115 AIN1 raw/mV (SDA=GPIO21, SCL=GPIO38, addr 0x48)
//
// Posture recognition itself runs on the Mac (tools/posture_lab, MediaPipe).
// Results go to the App through `sb-sim bridge --format posture-events`.
//
// IoT reporting: when Wi-Fi STA is connected and factory NVS `prov` has the
// MQTT identity, the firmware connects to `prov/mqtt_uri` (esp-mqtt, ws:// or
// mqtt://) with client_id = device_id and publishes hello/status/heartbeat on
// `smartbottle/v1/devices/<device_id>/...`; the retained LWT marks it offline.
// Heartbeats carry weight_g (HX711) and tds_ppm (ADS1115 AIN1, DFRobot curve
// at the 25 C reference) when those sensors are present and return a sample.
//
// WiFi credentials are written at pairing time over BLE and stored in NVS
// (namespace "wifi", keys "ssid"/"pass"). secrets.h (gitignored) is only the
// factory/prototype fallback when NVS is empty; without either the firmware
// still starts the camera and HTTP and falls back to its own SoftAP.
//
// BLE provisioning service (see docs/device-management/provisioning.md):
//   6f2a0001-7a3c-4e2b-9c5d-1a2b3c4d5e6f  service
//   6f2a0002-...  write (chunked ASCII lines: "SSID:<ssid>\nPASS:<pass>\n")
//   6f2a0003-...  read/notify status ("idle", "saved", "error:...")
//   6f2a0004-...  read device info JSON

#include <Arduino.h>
#include <WiFi.h>
#include <HX711.h>
#include <Wire.h>
#include <Preferences.h>
#include <NimBLEDevice.h>
#include <math.h>
#include "driver/i2s_std.h"
#include "esp_camera.h"
#include "esp_crt_bundle.h"
#include "esp_http_client.h"
#include "esp_http_server.h"
#include "esp_psram.h"
#include "esp_timer.h"
#include "mqtt_client.h"  // esp-mqtt from the Arduino core (supports ws:// URIs)

#if __has_include("secrets.h")
#include "secrets.h"
#define HAVE_WIFI_SECRETS 1
#else
#define HAVE_WIFI_SECRETS 0
#endif

// CAMERA_MODEL_ESP32S3_EYE pin map — matches the SCCB scan measured over
// MicroPython on this board (ack at 0x30 only with XCLK >= 2 MHz).
#define PIN_XCLK 15
#define PIN_SIOD 4
#define PIN_SIOC 5
#define PIN_VSYNC 6
#define PIN_HREF 7
#define PIN_PCLK 13
#define PIN_D0 11
#define PIN_D1 9
#define PIN_D2 8
#define PIN_D3 10
#define PIN_D4 12
#define PIN_D5 18
#define PIN_D6 17
#define PIN_D7 16
// PWDN / RESET are not wired on the FPC breakout.
#define PIN_PWDN -1
#define PIN_RESET -1

// MAX98357A test tone (I2S TX). The camera owns GPIO4-18, so use free header
// pins. Wiring: BCLK->GPIO40, LRC->GPIO41, DIN->GPIO42, SD->3V3, Vin->5V,
// GND->GND; speaker goes to the module's screw terminal (BTL, not GND).
#define PIN_I2S_BCLK 40
#define PIN_I2S_LRC 41
#define PIN_I2S_DIN 42

// HX711 load cell (5 kg scale frame). Free header pins on this board: the
// camera owns 4-18, I2S owns 40-42, USB-JTAG owns 19-20, and 33-37 are used by
// the N16R8 flash/PSRAM. VCC->3V3, GND->common ground, DT->GPIO1, SCK->GPIO2.
#define PIN_HX_DT 1
#define PIN_HX_SCK 2

// ADS1115 (TDS analog front-end). The camera uses its own SCCB pins (GPIO4/5),
// so the general I2C bus goes on free header pins 21/38. ADDR->GND = 0x48.
// TDS board AOUT (0-2.3 V) goes straight to AIN1; no divider.
#define PIN_I2C_SDA 21
#define PIN_I2C_SCL 38
#define ADS1115_ADDR 0x48
#define ADS1115_REG_CONVERSION 0x00
#define ADS1115_REG_CONFIG 0x01
// OS=1, MUX=AIN1 single-ended, PGA=+/-4.096 V, single-shot, 128 SPS,
// comparator disabled. 0xD383 = AIN1 at 0.125 mV/LSB.
#define ADS1115_CONFIG_AIN1 0xD383

#define PART_BOUNDARY "123456789000000000000987654321"
#define FW_VERSION "1.0.2"
#define MODEL "smart-bottle-s3"
#define CHIP "esp32s3"
#ifndef MQTT_HEARTBEAT_INTERVAL_MS
#define MQTT_HEARTBEAT_INTERVAL_MS 30000UL
#endif

// SoftAP fallback: fixed, printed in the serial log, no secrets needed.
#ifndef AP_SSID
#define AP_SSID "s3cam-posture"
#endif
#ifndef AP_PASSWORD
#define AP_PASSWORD "posture1234"
#endif

// BLE WiFi provisioning. The App finds the board by this service UUID, then
// writes "SSID:<ssid>\nPASS:<password>\n" in MTU-sized chunks. The board saves
// both values to NVS, notifies "saved", and reboots into the new network.
#define PROV_SERVICE_UUID "6f2a0001-7a3c-4e2b-9c5d-1a2b3c4d5e6f"
#define PROV_DATA_UUID "6f2a0002-7a3c-4e2b-9c5d-1a2b3c4d5e6f"
#define PROV_STATUS_UUID "6f2a0003-7a3c-4e2b-9c5d-1a2b3c4d5e6f"
#define PROV_INFO_UUID "6f2a0004-7a3c-4e2b-9c5d-1a2b3c4d5e6f"
static const char *STREAM_CONTENT_TYPE = "multipart/x-mixed-replace;boundary=" PART_BOUNDARY;
static const char *STREAM_BOUNDARY = "\r\n--" PART_BOUNDARY "\r\n";
static const char *STREAM_PART = "Content-Type: image/jpeg\r\nContent-Length: %u\r\n\r\n";

static httpd_handle_t server = NULL;
static httpd_handle_t audioServer = NULL;
static size_t psramSize = 0;
static uint16_t frameWidth = 0;
static uint16_t frameHeight = 0;
static uint32_t framesServed = 0;
static volatile bool streamActive = false;
static float streamFps = 0.0f;
static i2s_chan_handle_t txChan = NULL;
static uint32_t i2sRate = 16000;

// HX711 scale state. `hxCountsPerGram` is the raw-count delta per gram, i.e.
// grams = (raw - hxZeroOffset) / hxCountsPerGram. Both values persist in NVS;
// start uncalibrated at 1.0 / 0 and use /weight?tare=1 and /weight?scale=...
static HX711 hx711;
static Preferences hxPrefs;
static bool hxBegun = false;
static float hxCountsPerGram = 1.0f;
static long hxZeroOffset = 0;

static void logLine(const char *fmt, ...) {
  char buf[192];
  va_list args;
  va_start(args, fmt);
  vsnprintf(buf, sizeof(buf), fmt, args);
  va_end(args);
  Serial.println(buf);
  // Also mirror to UART0 so the CH343 USB-UART port shows the '#' logs.
  Serial0.println(buf);
}

static bool initCamera() {
  camera_config_t config = {};
  config.ledc_channel = LEDC_CHANNEL_0;
  config.ledc_timer = LEDC_TIMER_0;
  config.pin_d0 = PIN_D0;
  config.pin_d1 = PIN_D1;
  config.pin_d2 = PIN_D2;
  config.pin_d3 = PIN_D3;
  config.pin_d4 = PIN_D4;
  config.pin_d5 = PIN_D5;
  config.pin_d6 = PIN_D6;
  config.pin_d7 = PIN_D7;
  config.pin_xclk = PIN_XCLK;
  config.pin_pclk = PIN_PCLK;
  config.pin_vsync = PIN_VSYNC;
  config.pin_href = PIN_HREF;
  config.pin_sccb_sda = PIN_SIOD;
  config.pin_sccb_scl = PIN_SIOC;
  config.pin_pwdn = PIN_PWDN;
  config.pin_reset = PIN_RESET;
  config.xclk_freq_hz = 20000000;
  config.pixel_format = PIXFORMAT_JPEG;
  config.frame_size = psramSize ? FRAMESIZE_VGA : FRAMESIZE_QVGA;
  config.jpeg_quality = 12;
  config.fb_location = psramSize ? CAMERA_FB_IN_PSRAM : CAMERA_FB_IN_DRAM;
  config.fb_count = psramSize ? 2 : 1;
  config.grab_mode = psramSize ? CAMERA_GRAB_LATEST : CAMERA_GRAB_WHEN_EMPTY;
  // pin_sccb_sda is set, so this field is ignored; -1 keeps it off Wire.
  config.sccb_i2c_port = -1;
  config.jpeg_buffer_size = 0;

  esp_err_t rc = esp_camera_init(&config);
  if (rc != ESP_OK) {
    logLine("# cam init rc=0x%x (%s)", rc, esp_err_to_name(rc));
    return false;
  }
  sensor_t *sensor = esp_camera_sensor_get();
  sensor->set_vflip(sensor, 1);  // EYE module mounts the sensor upside down
  frameWidth = sensor->status.framesize == FRAMESIZE_VGA ? 640 : 320;
  frameHeight = sensor->status.framesize == FRAMESIZE_VGA ? 480 : 240;
  logLine("# cam init rc=0 (ESP_OK) size=%ux%u", frameWidth, frameHeight);
  logLine(
      "sensor: pid=0x%02x ver=0x%02x midh=0x%02x midl=0x%02x addr=0x30",
      sensor->id.PID, sensor->id.VER, sensor->id.MIDH, sensor->id.MIDL);
  return true;
}

static Preferences wifiPrefs;
static String wifiSsid;
static String wifiPass;
static bool wifiStaConnected = false;

// Load credentials written by the App first; secrets.h is the factory fallback
// for this prototype board. NVS always wins so a re-provision does not get
// silently overridden by a stale compile-time SSID.
static void loadWifiCredentials() {
  wifiPrefs.begin("wifi", false);
  wifiSsid = wifiPrefs.getString("ssid", "");
  wifiPass = wifiPrefs.getString("pass", "");
  if (wifiSsid.length() > 0) {
    logLine("# wifi creds from nvs ssid=%s", wifiSsid.c_str());
    return;
  }
#if HAVE_WIFI_SECRETS
  wifiSsid = WIFI_SSID;
  wifiPass = WIFI_PASSWORD;
  logLine("# wifi creds from secrets.h ssid=%s", wifiSsid.c_str());
#else
  logLine("# wifi creds missing (waiting for BLE provisioning)");
#endif
}

static bool connectSta() {
  if (wifiSsid.length() == 0) {
    return false;
  }
  // Bring up netif/lwIP even when credentials fail: httpd_start() calls
  // socket(), which asserts inside lwIP if esp_netif was never initialised
  // (measured: "assert failed: xQueueSemaphoreTake queue.c:1709"). WiFi.mode()
  // runs wifiLowLevelInit() -> Network.begin().
  WiFi.mode(WIFI_STA);
#ifdef WIFI_CHANNEL
  WiFi.begin(wifiSsid.c_str(), wifiPass.c_str(), WIFI_CHANNEL);
#else
  WiFi.begin(wifiSsid.c_str(), wifiPass.c_str());
#endif
  WiFi.setSleep(false);
  for (int i = 0; i < 40 && WiFi.status() != WL_CONNECTED; i++) {
    delay(250);
  }
  if (WiFi.status() == WL_CONNECTED) {
    logLine("# wifi sta ip=%s rssi=%d", WiFi.localIP().toString().c_str(), WiFi.RSSI());
    return true;
  }
  logLine("# wifi connect timeout ssid=%s, falling back to softAP", wifiSsid.c_str());
  return false;
}

static void connectWifi() {
  loadWifiCredentials();
  if (connectSta()) {
    wifiStaConnected = true;
    return;
  }

  // Show what the board can actually see on 2.4 GHz; the Mac can only list
  // 2.4 GHz APs when it is idle on the 5 GHz side, and macOS redacts SSIDs.
  int n = WiFi.scanNetworks(false, true);
  logLine("# wifi scan: %d networks", n);
  for (int i = 0; i < n && i < 24; i++) {
    logLine(
        "#   %-20s ch=%2d rssi=%3d %s", WiFi.SSID(i).c_str(), (int)WiFi.channel(i), (int)WiFi.RSSI(i),
        WiFi.encryptionType(i) == WIFI_AUTH_OPEN ? "open" : "secured");
  }
  WiFi.scanDelete();

  // No credentials (or they failed): host our own 2.4 GHz AP so the Mac can
  // reach the HTTP endpoints without knowing the household SSID. The board
  // never needs internet for this chain — posture_lab and the MQTT bridge both
  // run on the Mac.
  WiFi.mode(WIFI_AP);
  WiFi.softAP(AP_SSID, AP_PASSWORD);
  logLine("# wifi ap ssid=%s ip=%s", AP_SSID, WiFi.softAPIP().toString().c_str());
}

// ---------------------------------------------------------------------------
// Provisioning identity + activation callback
//
// Factory NVS (namespace "prov", written by tools/provision) carries the
// one-device-one-secret identity:
//   device_id, mqtt_user, mqtt_pass, mqtt_uri, api_base, activation
// After Wi-Fi comes up it POSTs the identity to /api/v1/device/activate and
// connects MQTT for hello/status/heartbeat/LWT reporting (see below).
// Only presence flags are printed; the token/password stay secret.
// ---------------------------------------------------------------------------
static Preferences provPrefs;
static String provDeviceId;
static String provActivationToken;
static String provApiBase;
static String provMqttUri;
static String provMqttUser;
static String provMqttPass;

static void loadProvisioningIdentity() {
  provPrefs.begin("prov", true);
  provDeviceId = provPrefs.getString("device_id", "");
  provActivationToken = provPrefs.getString("activation", "");
  provApiBase = provPrefs.getString("api_base", "");
  provMqttUri = provPrefs.getString("mqtt_uri", "");
  provMqttUser = provPrefs.getString("mqtt_user", "");
  provMqttPass = provPrefs.getString("mqtt_pass", "");
  provPrefs.end();
  if (provDeviceId.length() == 0) {
    logLine("# prov identity missing (factory NVS not written)");
    return;
  }
  logLine(
      "# prov identity device_id=%s api_base=%s mqtt_uri=%s token=%s mqtt_pass=%s",
      provDeviceId.c_str(), provApiBase.c_str(), provMqttUri.c_str(),
      provActivationToken.length() > 0 ? "set" : "missing",
      provMqttPass.length() > 0 ? "set" : "missing");
}

static bool activateDeviceOnce() {
  if (provDeviceId.length() == 0 || provActivationToken.length() == 0 ||
      provApiBase.length() == 0) {
    return false;
  }
  String base = provApiBase;
  while (base.endsWith("/")) {
    base.remove(base.length() - 1);
  }
  String url = base + "/api/v1/device/activate";
  String body = "{\"device_id\":\"" + provDeviceId +
                "\",\"activation_token\":\"" + provActivationToken +
                "\",\"fw_version\":\"" FW_VERSION "\",\"model\":\"smart-bottle-s3\"}";

  esp_http_client_config_t config = {};
  config.url = url.c_str();
  config.timeout_ms = 8000;
  config.method = HTTP_METHOD_POST;
  config.crt_bundle_attach = esp_crt_bundle_attach;
  esp_http_client_handle_t client = esp_http_client_init(&config);
  if (client == nullptr) {
    logLine("# activate: http client init failed");
    return false;
  }
  esp_http_client_set_header(client, "Content-Type", "application/json");
  esp_http_client_set_post_field(client, body.c_str(), body.length());
  esp_err_t err = esp_http_client_perform(client);
  int status = esp_http_client_get_status_code(client);
  esp_http_client_cleanup(client);
  if (err == ESP_OK && status >= 200 && status < 300) {
    logLine("# activated device_id=%s status=%d", provDeviceId.c_str(), status);
    return true;
  }
  logLine(
      "# activate failed device_id=%s err=%d status=%d", provDeviceId.c_str(),
      (int)err, status);
  return false;
}

static void activationTask(void *arg) {
  (void)arg;
  for (int attempt = 1; attempt <= 3; attempt++) {
    if (activateDeviceOnce()) {
      break;
    }
    vTaskDelay(pdMS_TO_TICKS(3000));
  }
  vTaskDelete(nullptr);
}

static void startActivationIfProvisioned() {
  if (!wifiStaConnected || provDeviceId.length() == 0) {
    return;
  }
  xTaskCreate(activationTask, "sb-activate", 8192, nullptr, 1, nullptr);
}

// ---------------------------------------------------------------------------
// IoT MQTT reporting (hello / status / heartbeat / retained LWT)
//
// Broker ACL scopes the device client to smartbottle/v1/devices/%c/#, so the
// client id MUST equal device_id. `prov/mqtt_uri` may be ws://...:8080/mqtt
// (gateway WebSocket) or mqtt://...:1883. Losing the connection triggers the
// broker's retained "status online=false reason=lwt" automatically.
// ---------------------------------------------------------------------------
static esp_mqtt_client_handle_t mqttClient = nullptr;
static volatile bool mqttConnected = false;
static volatile bool mqttJustConnected = false;
static unsigned long lastMqttHeartbeatMs = 0;
static String mqttUsername;
static char mqttWillTopic[160];
static char mqttWillPayload[192];

static String jsonEscape(const String &in) {
  String out;
  out.reserve(in.length() + 8);
  for (size_t i = 0; i < in.length(); i++) {
    char c = in[i];
    if (c == '"' || c == '\\') {
      out += '\\';
      out += c;
    } else if (c == '\n') {
      out += "\\n";
    } else if (c == '\r') {
      out += "\\r";
    } else if (c == '\t') {
      out += "\\t";
    } else if ((unsigned char)c < 0x20) {
      char buf[8];
      snprintf(buf, sizeof(buf), "\\u%04x", (unsigned char)c);
      out += buf;
    } else {
      out += c;
    }
  }
  return out;
}

static int publishMqtt(const char *suffix, const String &payload, bool retain) {
  if (mqttClient == nullptr || !mqttConnected) {
    return -1;
  }
  char topic[160];
  snprintf(topic, sizeof(topic), "smartbottle/v1/devices/%s/%s",
           provDeviceId.c_str(), suffix);
  // enqueue() is non-blocking; publish() can block the loop for up to 10 s.
  return esp_mqtt_client_enqueue(mqttClient, topic, payload.c_str(),
                                 (int)payload.length(), 1, retain, false);
}

static void sendMqttHello() {
  String payload;
  payload.reserve(256);
  payload += "{\"v\":1,\"type\":\"hello\",\"device_id\":\"";
  payload += jsonEscape(provDeviceId);
  payload += "\",\"model\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION
             "\",\"chip\":\"" CHIP "\",\"mac\":\"";
  payload += jsonEscape(WiFi.macAddress());
  payload += "\"}";
  if (publishMqtt("hello", payload, false) < 0) {
    logLine("# mqtt hello enqueue failed");
  }
}

static void sendMqttStatus(bool online, const char *reason) {
  bool sta = WiFi.status() == WL_CONNECTED;
  String payload;
  payload.reserve(384);
  payload += "{\"v\":1,\"type\":\"status\",\"device_id\":\"";
  payload += jsonEscape(provDeviceId);
  payload += "\",\"online\":";
  payload += online ? "true" : "false";
  payload += ",\"model\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION "\"";
  payload += ",\"rssi_dbm\":";
  payload += String(sta ? WiFi.RSSI() : -127);
  payload += ",\"ip\":\"";
  payload += jsonEscape(sta ? WiFi.localIP().toString() : String(""));
  payload += "\",\"ssid\":\"";
  payload += jsonEscape(sta ? WiFi.SSID() : String(""));
  payload += "\",\"uptime_s\":";
  payload += String((unsigned long)(millis() / 1000UL));
  payload += ",\"free_heap_bytes\":";
  payload += String((unsigned long)ESP.getFreeHeap());
  if (reason != nullptr && reason[0] != '\0') {
    payload += ",\"reason\":\"";
    payload += reason;
    payload += "\"";
  }
  payload += "}";
  if (publishMqtt("status", payload, true) < 0) {
    logLine("# mqtt status enqueue failed online=%d", online ? 1 : 0);
  }
}

static bool readHeartbeatWeightG(long *gramsOut);
static bool readHeartbeatTdsPpm(int *ppmOut);

static void sendMqttHeartbeat() {
  bool sta = WiFi.status() == WL_CONNECTED;
  String payload;
  payload.reserve(512);
  payload += "{\"v\":1,\"type\":\"heartbeat\",\"device_id\":\"";
  payload += jsonEscape(provDeviceId);
  payload += "\",\"model\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION "\"";
  payload += ",\"rssi_dbm\":";
  payload += String(sta ? WiFi.RSSI() : -127);
  payload += ",\"ip\":\"";
  payload += jsonEscape(sta ? WiFi.localIP().toString() : String(""));
  payload += "\",\"ssid\":\"";
  payload += jsonEscape(sta ? WiFi.SSID() : String(""));
  payload += "\",\"uptime_s\":";
  payload += String((unsigned long)(millis() / 1000UL));
  payload += ",\"free_heap_bytes\":";
  payload += String((unsigned long)ESP.getFreeHeap());
  long weightG = 0;
  bool hasWeight = readHeartbeatWeightG(&weightG);
  if (hasWeight) {
    payload += ",\"weight_g\":";
    payload += String(weightG);
  }
  int tdsPpm = 0;
  bool hasTds = readHeartbeatTdsPpm(&tdsPpm);
  if (hasTds) {
    payload += ",\"tds_ppm\":";
    payload += String(tdsPpm);
  }
  payload += "}";
  if (publishMqtt("heartbeat", payload, false) < 0) {
    logLine("# mqtt heartbeat enqueue failed");
  } else {
    logLine("# mqtt heartbeat weight=%ld tds=%d",
            hasWeight ? weightG : -1L, hasTds ? tdsPpm : -1);
  }
}

static void mqttEventHandler(void *, esp_event_base_t, int32_t eventId,
                             void *eventData) {
  (void)eventData;
  switch (static_cast<esp_mqtt_event_id_t>(eventId)) {
    case MQTT_EVENT_CONNECTED:
      mqttConnected = true;
      mqttJustConnected = true;
      logLine("# mqtt connected device_id=%s", provDeviceId.c_str());
      break;
    case MQTT_EVENT_DISCONNECTED:
      mqttConnected = false;
      logLine("# mqtt disconnected");
      break;
    case MQTT_EVENT_ERROR:
      logLine("# mqtt error");
      break;
    default:
      break;
  }
}

static void startMqttIfProvisioned() {
  if (mqttClient != nullptr) {
    return;
  }
  if (!wifiStaConnected || WiFi.status() != WL_CONNECTED ||
      provDeviceId.length() == 0 || provMqttUri.length() == 0 ||
      provMqttPass.length() == 0) {
    logLine("# mqtt skipped (wifi=%d device_id=%d uri=%d pass=%d)",
            wifiStaConnected ? 1 : 0, provDeviceId.length() > 0 ? 1 : 0,
            provMqttUri.length() > 0 ? 1 : 0, provMqttPass.length() > 0 ? 1 : 0);
    return;
  }

  mqttUsername = provMqttUser.length() > 0 ? provMqttUser : provDeviceId;
  snprintf(mqttWillTopic, sizeof(mqttWillTopic),
           "smartbottle/v1/devices/%s/status", provDeviceId.c_str());
  snprintf(mqttWillPayload, sizeof(mqttWillPayload),
           "{\"v\":1,\"device_id\":\"%s\",\"online\":false,\"reason\":\"lwt\"}",
           provDeviceId.c_str());

  esp_mqtt_client_config_t cfg = {};
  cfg.broker.address.uri = provMqttUri.c_str();
  cfg.credentials.client_id = provDeviceId.c_str();
  cfg.credentials.username = mqttUsername.c_str();
  cfg.credentials.authentication.password = provMqttPass.c_str();
  cfg.session.last_will.topic = mqttWillTopic;
  cfg.session.last_will.msg = mqttWillPayload;
  cfg.session.last_will.msg_len = (int)strlen(mqttWillPayload);
  cfg.session.last_will.qos = 1;
  cfg.session.last_will.retain = 1;
  cfg.session.keepalive = 30;
  cfg.network.reconnect_timeout_ms = 5000;
  cfg.buffer.size = 1024;

  mqttClient = esp_mqtt_client_init(&cfg);
  if (mqttClient == nullptr) {
    logLine("# mqtt init failed");
    return;
  }
  esp_mqtt_client_register_event(mqttClient, MQTT_EVENT_ANY,
                                 mqttEventHandler, nullptr);
  esp_err_t err = esp_mqtt_client_start(mqttClient);
  logLine("# mqtt start uri=%s user=%s rc=%d", provMqttUri.c_str(),
          mqttUsername.c_str(), (int)err);
  if (err != ESP_OK) {
    esp_mqtt_client_destroy(mqttClient);
    mqttClient = nullptr;
  }
}

// Called from loop() BEFORE the streamActive early-return so the retained
// online status and periodic heartbeat keep flowing during MJPEG streaming.
static void mqttTick() {
  if (mqttJustConnected) {
    mqttJustConnected = false;
    sendMqttHello();
    sendMqttStatus(true, nullptr);
    sendMqttHeartbeat();
    lastMqttHeartbeatMs = millis();
    logLine("# mqtt hello/status/heartbeat sent");
  }
  unsigned long now = millis();
  if (mqttConnected &&
      (unsigned long)(now - lastMqttHeartbeatMs) >=
          MQTT_HEARTBEAT_INTERVAL_MS) {
    lastMqttHeartbeatMs = now;
    sendMqttHeartbeat();
  }
}

// ---------------------------------------------------------------------------
// BLE WiFi provisioning
// ---------------------------------------------------------------------------
static bool bleStarted = false;
static bool bleConnected = false;
static char bleDeviceName[16] = "SB-S3";
static String provLine;
static String provSsid;
static String provStatus = "idle";
static NimBLECharacteristic *provStatusChar = nullptr;
static NimBLECharacteristic *provInfoChar = nullptr;
static uint32_t rebootAtMs = 0;

static void setProvStatus(const String &value) {
  provStatus = value;
  if (provStatusChar != nullptr) {
    provStatusChar->setValue(value.c_str());
    provStatusChar->notify();
  }
  logLine("# ble status: %s", value.c_str());
}

static String provInfoJson() {
  String info = "{\"name\":\"";
  info += bleDeviceName;
  info += "\",\"fw\":\"smart-bottle-s3\",\"fw_version\":\"" FW_VERSION "\",\"state\":\"";
  info += wifiStaConnected ? "sta" : "ap";
  if (provDeviceId.length() > 0) {
    info += "\",\"device_id\":\"";
    info += provDeviceId;
  }
  info += "\"}";
  return info;
}

static void scheduleReboot(uint32_t delayMs) {
  rebootAtMs = millis() + delayMs;
  if (provInfoChar != nullptr) {
    provInfoChar->setValue(provInfoJson().c_str());
  }
}

static void applyWifiProvision() {
  // Do not trim the values here: the SSID/password may legitimately contain
  // spaces at either end, and the App already trims the SSID field.
  if (provSsid.length() == 0) {
    setProvStatus("error:ssid empty");
    return;
  }
  if (provSsid.length() > 32) {
    setProvStatus("error:ssid too long");
    return;
  }
  if (wifiPass.length() > 63) {
    setProvStatus("error:pass too long");
    return;
  }
  wifiPrefs.putString("ssid", provSsid);
  wifiPrefs.putString("pass", wifiPass);
  logLine("# wifi provisioned ssid=%s, rebooting", provSsid.c_str());
  setProvStatus("saved");
  scheduleReboot(1200);
}

static void handleProvLine(String line) {
  if (line.length() == 0) {
    return;
  }
  if (line.startsWith("SSID:")) {
    provSsid = line.substring(5);
    setProvStatus("ssid");
  } else if (line.startsWith("PASS:")) {
    wifiPass = line.substring(5);
    applyWifiProvision();
  } else if (line == "PING") {
    setProvStatus("pong");
  } else if (line == "RESET") {
    wifiPrefs.remove("ssid");
    wifiPrefs.remove("pass");
    setProvStatus("reset");
    scheduleReboot(800);
  } else {
    setProvStatus("error:unknown command");
  }
}

class ProvDataCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic *chr, NimBLEConnInfo &) override {
    const NimBLEAttValue &raw = chr->getValue();
    for (size_t i = 0; i < raw.size(); i++) {
      char c = (char)raw.data()[i];
      if (c == '\n') {
        handleProvLine(provLine);
        provLine = "";
      } else if (c != '\r') {
        if (provLine.length() < 256) {
          provLine += c;
        } else {
          provLine = "";
          setProvStatus("error:line too long");
        }
      }
    }
  }
};

class ProvServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer *, NimBLEConnInfo &) override {
    bleConnected = true;
    logLine("# ble client connected");
    if (rebootAtMs == 0) {
      setProvStatus("connected");
    }
  }

  void onDisconnect(NimBLEServer *, NimBLEConnInfo &, int reason) override {
    bleConnected = false;
    provLine = "";
    logLine("# ble client disconnected reason=%d", reason);
  }
};

static void startBleProvisioning() {
  if (bleStarted) {
    return;
  }
  // N16R8 MAC suffix is unique per board and stays stable across reboots.
  snprintf(bleDeviceName, sizeof(bleDeviceName), "SB-S3-%04X", (uint16_t)(ESP.getEfuseMac() & 0xFFFF));
  if (!NimBLEDevice::init(bleDeviceName)) {
    logLine("# ble init failed");
    return;
  }
  NimBLEDevice::setPower(ESP_PWR_LVL_P9);

  NimBLEServer *bleServer = NimBLEDevice::createServer();
  bleServer->setCallbacks(new ProvServerCallbacks());
  bleServer->advertiseOnDisconnect(true);

  NimBLEService *svc = bleServer->createService(PROV_SERVICE_UUID);

  NimBLECharacteristic *data = svc->createCharacteristic(
      PROV_DATA_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  data->setCallbacks(new ProvDataCallbacks());

  provStatusChar = svc->createCharacteristic(
      PROV_STATUS_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY);
  provStatusChar->setValue(provStatus.c_str());

  provInfoChar = svc->createCharacteristic(PROV_INFO_UUID, NIMBLE_PROPERTY::READ);
  provInfoChar->setValue(provInfoJson().c_str());

  svc->start();

  NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
  // Enable the scan response first: NimBLE puts the name there while the
  // service UUID stays in the main packet (flags + 128-bit UUID = 21 B). A
  // 33-byte main packet would overflow the legacy 31-byte limit.
  adv->enableScanResponse(true);
  adv->setName(bleDeviceName);
  adv->addServiceUUID(PROV_SERVICE_UUID);
  adv->start();

  bleStarted = true;
  logLine("# ble provisioning ready name=%s", bleDeviceName);
}

static esp_err_t jpgHandler(httpd_req_t *req) {
  camera_fb_t *fb = esp_camera_fb_get();
  if (!fb) {
    logLine("JPEG: empty");
    httpd_resp_send_500(req);
    return ESP_FAIL;
  }
  httpd_resp_set_type(req, "image/jpeg");
  httpd_resp_set_hdr(req, "Content-Disposition", "inline; filename=capture.jpg");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  esp_err_t res = httpd_resp_send(req, (const char *)fb->buf, fb->len);
  esp_camera_fb_return(fb);
  if (res == ESP_OK) {
    framesServed++;
  }
  return res;
}

static esp_err_t streamHandler(httpd_req_t *req) {
  esp_err_t res = httpd_resp_set_type(req, STREAM_CONTENT_TYPE);
  if (res != ESP_OK) {
    return res;
  }
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");

  streamActive = true;
  int64_t lastFrameUs = 0;
  char partBuf[96];

  while (true) {
    camera_fb_t *fb = esp_camera_fb_get();
    if (!fb) {
      logLine("JPEG: empty");
      res = ESP_FAIL;
      break;
    }
    if (res == ESP_OK) {
      res = httpd_resp_send_chunk(req, STREAM_BOUNDARY, strlen(STREAM_BOUNDARY));
    }
    if (res == ESP_OK) {
      size_t hlen = snprintf(partBuf, sizeof(partBuf), STREAM_PART, (unsigned)fb->len);
      res = httpd_resp_send_chunk(req, partBuf, hlen);
    }
    if (res == ESP_OK) {
      res = httpd_resp_send_chunk(req, (const char *)fb->buf, fb->len);
    }
    esp_camera_fb_return(fb);

    if (res != ESP_OK) {
      break;  // client went away
    }
    framesServed++;

    int64_t nowUs = esp_timer_get_time();
    if (lastFrameUs) {
      float ms = (nowUs - lastFrameUs) / 1000.0f;
      if (ms > 0) {
        streamFps = 1000.0f / ms;
      }
    }
    lastFrameUs = nowUs;
  }

  streamActive = false;
  return res;
}

static esp_err_t statusHandler(httpd_req_t *req) {
  char buf[192];
  // Keep the String alive for the snprintf: toString().c_str() on a temporary
  // would dangle.
  String ip = "";
  int rssi = 0;
  if (WiFi.getMode() & WIFI_MODE_AP) {
    ip = WiFi.softAPIP().toString();
  } else if (WiFi.status() == WL_CONNECTED) {
    ip = WiFi.localIP().toString();
    rssi = WiFi.RSSI();
  }
  snprintf(
      buf, sizeof(buf),
      "{\"wifi\":\"%s\",\"rssi\":%d,\"psram\":%u,\"frames\":%u,\"fps\":%.1f}",
      ip.c_str(), rssi, (unsigned)psramSize, (unsigned)framesServed, streamFps);
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  return httpd_resp_send(req, buf, HTTPD_RESP_USE_STRLEN);
}

static esp_err_t indexHandler(httpd_req_t *req) {
  httpd_resp_set_type(req, "text/plain");
  return httpd_resp_send(
      req,
      "smart-bottle-s3\n/jpg  one frame\n/stream  MJPEG\n/status  JSON\n"
      "/tone  I2S test tone\n/play?scene=drink|posture&volume=0-100  reminder prompt\n"
      "/playurl?url=http://host/clip.wav&volume=0-100  stream WAV\n"
      "/weight  HX711 raw/grams; ?tare=1 zeroes, ?scale=<counts/g> calibrates\n"
      "/tds  ADS1115 AIN1 raw/mV\n"
      "audio + weight + tds endpoints also on port 81 (usable while /stream is open)\n",
      HTTPD_RESP_USE_STRLEN);
}

static bool initI2s() {
  i2s_chan_config_t chanCfg = I2S_CHANNEL_DEFAULT_CONFIG(I2S_NUM_0, I2S_ROLE_MASTER);
  chanCfg.auto_clear = true;  // output silence between writes instead of the last sample
  esp_err_t rc = i2s_new_channel(&chanCfg, &txChan, NULL);
  if (rc != ESP_OK) {
    logLine("# i2s new_channel rc=0x%x (%s)", rc, esp_err_to_name(rc));
    txChan = NULL;
    return false;
  }

  i2s_std_config_t cfg = {};
  cfg.clk_cfg = I2S_STD_CLK_DEFAULT_CONFIG(16000);
  cfg.slot_cfg =
      I2S_STD_PHILIPS_SLOT_DEFAULT_CONFIG(I2S_DATA_BIT_WIDTH_16BIT, I2S_SLOT_MODE_STEREO);
  cfg.gpio_cfg.mclk = I2S_GPIO_UNUSED;
  cfg.gpio_cfg.bclk = (gpio_num_t)PIN_I2S_BCLK;
  cfg.gpio_cfg.ws = (gpio_num_t)PIN_I2S_LRC;
  cfg.gpio_cfg.dout = (gpio_num_t)PIN_I2S_DIN;
  cfg.gpio_cfg.din = I2S_GPIO_UNUSED;

  rc = i2s_channel_init_std_mode(txChan, &cfg);
  if (rc == ESP_OK) {
    rc = i2s_channel_enable(txChan);
  }
  if (rc != ESP_OK) {
    logLine("# i2s init rc=0x%x (%s)", rc, esp_err_to_name(rc));
    i2s_del_channel(txChan);
    txChan = NULL;
    return false;
  }
  i2sRate = 16000;
  logLine("# i2s ready bclk=%d lrc=%d din=%d", PIN_I2S_BCLK, PIN_I2S_LRC, PIN_I2S_DIN);
  return true;
}

// HX711 load cell. Shares free GPIO1/2 with the camera (GPIO4-18) and I2S
// speaker (GPIO40-42) so all three can run together. /weight is registered on
// both HTTP servers: port 80 is enough when idle, port 81 stays reachable while
// /stream holds the main server's single client slot.
static void initHx711() {
  static bool prefsReady = false;
  static bool warned = false;
  if (!prefsReady) {
    hxPrefs.begin("hx711", false);
    prefsReady = true;
  }
  if (hxBegun) {
    return;
  }
  // DOUT idles high until a conversion is ready. A missing/miswired HX711
  // leaves it high, and HX711::begin()/read() would block boot waiting for it,
  // so only initialise when the line is already low and retry lazily.
  //
  // PD_SCK must idle low: a high pulse longer than 60us puts the HX711 into
  // power-down, and it then needs ~400ms after PD_SCK returns low before the
  // first conversion. Drive SCK low once and leave it there. Do NOT probe SCK
  // with INPUT_PULLUP on every request: that re-enters power-down and resets
  // the 400ms window before DOUT can ever go low.
  static bool sckWoken = false;
  if (!sckWoken) {
    pinMode(PIN_HX_SCK, OUTPUT);
    digitalWrite(PIN_HX_SCK, LOW);
    sckWoken = true;
    unsigned long wakeStart = millis();
    while (millis() - wakeStart < 500) {
      pinMode(PIN_HX_DT, INPUT_PULLUP);
      if (digitalRead(PIN_HX_DT) == LOW) {
        break;
      }
      delay(10);
    }
  }
  pinMode(PIN_HX_DT, INPUT_PULLUP);
  delay(2);
  int dtUp = digitalRead(PIN_HX_DT);
  pinMode(PIN_HX_DT, INPUT_PULLDOWN);
  delay(2);
  int dtDown = digitalRead(PIN_HX_DT);
  pinMode(PIN_HX_DT, INPUT_PULLUP);
  if (dtUp != dtDown) {
    if (!warned) {
      logLine("# hx711 dt floating (up=%d down=%d), check DT wire", dtUp,
              dtDown);
      warned = true;
    }
    return;
  }
  if (digitalRead(PIN_HX_DT) == HIGH) {
    if (!warned) {
      logLine("# hx711 not ready (dt=%d sck=%d) sckDrive=%d", PIN_HX_DT,
              PIN_HX_SCK, digitalRead(PIN_HX_SCK));
      warned = true;
    }
    return;
  }
  hx711.begin(PIN_HX_DT, PIN_HX_SCK);
  hxCountsPerGram = hxPrefs.getFloat("scale", 1.0f);
  if (hxCountsPerGram <= 0.0f) {
    hxCountsPerGram = 1.0f;
  }
  hxZeroOffset = hxPrefs.getLong("offset", 0);
  hx711.set_scale(hxCountsPerGram);
  hx711.set_offset(hxZeroOffset);
  hxBegun = true;
  logLine(
      "# hx711 ready dt=%d sck=%d scale=%.4f offset=%ld", PIN_HX_DT, PIN_HX_SCK,
      hxCountsPerGram, hxZeroOffset);
}

// ADS1115 over I2C. The camera's SCCB is bit-banged by esp32-camera on
// GPIO4/5, so this bus is independent. TDS AOUT is a high-impedance analog
// source; ADS1115 AIN1 is single-ended against GND.
static bool ads1115Present = false;

static void initI2c() {
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  Wire.setClock(100000);
  Wire.setTimeOut(50);
  logLine("# i2c sda=%d scl=%d", PIN_I2C_SDA, PIN_I2C_SCL);

  int found = 0;
  for (uint8_t addr = 1; addr < 127; addr++) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {
      logLine("# i2c device 0x%02x", addr);
      found++;
      if (addr == ADS1115_ADDR) {
        ads1115Present = true;
      }
    }
  }
  if (found == 0) {
    logLine("# i2c no devices (check SDA=%d SCL=%d)", PIN_I2C_SDA, PIN_I2C_SCL);
  } else if (!ads1115Present) {
    logLine("# i2c found %d device(s), no ADS1115 at 0x%02x", found, ADS1115_ADDR);
  }
}

static bool readAds1115(int16_t *rawOut, float *mvOut) {
  Wire.beginTransmission(ADS1115_ADDR);
  Wire.write(ADS1115_REG_CONFIG);
  Wire.write((uint8_t)(ADS1115_CONFIG_AIN1 >> 8));
  Wire.write((uint8_t)(ADS1115_CONFIG_AIN1 & 0xFF));
  if (Wire.endTransmission() != 0) {
    return false;
  }

  // Single-shot at 128 SPS takes 7.8 ms; leave margin for the internal
  // oscillator. The TDS node changes slowly, so one sample per request is fine.
  delay(15);

  Wire.beginTransmission(ADS1115_ADDR);
  Wire.write(ADS1115_REG_CONVERSION);
  if (Wire.endTransmission() != 0) {
    return false;
  }
  if (Wire.requestFrom((uint8_t)ADS1115_ADDR, (uint8_t)2) != 2) {
    return false;
  }
  uint16_t value = ((uint16_t)Wire.read() << 8) | (uint16_t)Wire.read();
  int16_t raw = (int16_t)value;
  *rawOut = raw;
  *mvOut = (float)raw * 4096.0f / 32768.0f;  // +/-4.096 V, 0.125 mV/LSB
  return true;
}

static esp_err_t tdsHandler(httpd_req_t *req) {
  int16_t raw = 0;
  float mv = 0.0f;
  bool ok = readAds1115(&raw, &mv);

  char buf[192];
  if (ok) {
    snprintf(
        buf, sizeof(buf),
        "{\"ok\":true,\"ready\":true,\"addr\":\"0x%02x\",\"channel\":\"AIN1\","
        "\"raw\":%d,\"mv\":%.2f}",
        ADS1115_ADDR, raw, mv);
  } else {
    snprintf(
        buf, sizeof(buf),
        "{\"ok\":false,\"ready\":false,\"addr\":\"0x%02x\",\"channel\":\"AIN1\","
        "\"error\":\"ads1115_read_failed\"}",
        ADS1115_ADDR);
  }
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  return httpd_resp_send(req, buf, HTTPD_RESP_USE_STRLEN);
}

// Heartbeat sensor fields. Both readers use the same sampling and conversion
// as the /weight and /tds HTTP endpoints (and sb-sim bridge --weight-url /
// --tds-url). They return false when the sensor is absent or has no sample,
// so the heartbeat omits that field instead of reporting a fake zero.
static bool readHeartbeatWeightG(long *gramsOut) {
  if (!hxBegun) {
    return false;
  }
  // scale=1 count/g is the uncalibrated default (NVS never written, or erased
  // by a full flash). Even if offset was tared, raw counts would show up as
  // hundreds of kilograms, so omit weight until scale is calibrated.
  if (hxCountsPerGram == 1.0f) {
    return false;
  }
  if (!hx711.wait_ready_timeout(300, 10)) {
    return false;
  }
  long raw = hx711.read_average(3);
  float grams = (float)(raw - hxZeroOffset) / hxCountsPerGram;
  if (!isfinite(grams)) {
    return false;
  }
  long rounded = lroundf(grams);
  if (rounded < 0) {
    rounded = 0;  // match bridge: no negative weight_g
  }
  *gramsOut = rounded;
  return true;
}

static int tdsPpmFromMv(float mv) {
  // DFRobot SEN0244 curve at the 25 C reference, identical to
  // tds_ppm_from_mv() in tools/device_sim/sb_sim/bridge.py.
  float v = mv / 1000.0f;
  float ec = (133.42f * v * v * v - 255.86f * v * v + 857.39f * v) * 0.5f;
  long ppm = lroundf(ec * 0.55f);
  if (ppm < 0) {
    ppm = 0;
  }
  if (ppm > 5000) {
    ppm = 5000;
  }
  return (int)ppm;
}

static bool readHeartbeatTdsPpm(int *ppmOut) {
  if (!ads1115Present) {
    return false;
  }
  int16_t raw = 0;
  float mv = 0.0f;
  if (!readAds1115(&raw, &mv)) {
    return false;
  }
  *ppmOut = tdsPpmFromMv(mv);
  return true;
}

static esp_err_t weightHandler(httpd_req_t *req) {
  initHx711();  // also opens the NVS namespace before any putFloat/putLong

  char query[128] = "";
  char value[32] = "";
  bool doTare = false;
  float requestedScale = 0.0f;
  if (httpd_req_get_url_query_str(req, query, sizeof(query)) == ESP_OK) {
    if (httpd_query_key_value(query, "tare", value, sizeof(value)) == ESP_OK) {
      doTare = strcmp(value, "1") == 0 || strcmp(value, "true") == 0;
    }
    if (httpd_query_key_value(query, "scale", value, sizeof(value)) == ESP_OK) {
      char *end = NULL;
      float parsed = strtof(value, &end);
      if (end != value && parsed > 0.0f) {
        requestedScale = parsed;
      }
    }
  }
  if (requestedScale > 0.0f) {
    hxCountsPerGram = requestedScale;
    hxPrefs.putFloat("scale", hxCountsPerGram);
    if (hxBegun) {
      hx711.set_scale(hxCountsPerGram);
    }
  }

  // HX711 converts at ~10 Hz: wait up to 300 ms so a request right after the
  // previous read still returns a sample instead of a spurious ready:false.
  bool ready = hxBegun && hx711.wait_ready_timeout(300, 10);
  long raw = 0;
  if (ready) {
    raw = hx711.read_average(3);
  }
  if (doTare && ready) {
    hxZeroOffset = raw;
    hx711.set_offset(hxZeroOffset);
    hxPrefs.putLong("offset", hxZeroOffset);
  }
  float grams = 0.0f;
  if (ready) {
    grams = (float)(raw - hxZeroOffset) / hxCountsPerGram;
  }

  char buf[224];
  snprintf(
      buf, sizeof(buf),
      "{\"ok\":true,\"ready\":%s,\"raw\":%ld,\"weight_g\":%.1f,"
      "\"scale\":%.4f,\"offset\":%ld}",
      ready ? "true" : "false", raw, grams, hxCountsPerGram, hxZeroOffset);
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  return httpd_resp_send(req, buf, HTTPD_RESP_USE_STRLEN);
}

// 1 kHz sine, 16 kHz stereo 16-bit. Keeps phase across buffers so chunk and
// segment boundaries do not click.
static bool playSegment(uint32_t freqHz, uint32_t ms, uint32_t volumePct, float *phase) {  if (!txChan) {
    return false;
  }
  static int16_t buf[256 * 2];
  const float amp = 9000.0f * (float)volumePct / 100.0f;
  const float step = 2.0f * (float)M_PI * (float)freqHz / 16000.0f;
  size_t target = (size_t)(16000ULL * ms / 1000ULL);
  size_t played = 0;
  while (played < target) {
    size_t frames = target - played < 256 ? target - played : 256;
    for (size_t i = 0; i < frames; i++) {
      int16_t s = 0;
      if (freqHz > 0) {
        s = (int16_t)(sinf(*phase) * amp);
        *phase += step;
        if (*phase >= 2.0f * (float)M_PI) {
          *phase -= 2.0f * (float)M_PI;
        }
      }
      buf[2 * i] = s;
      buf[2 * i + 1] = s;
    }
    size_t written = 0;
    esp_err_t rc =
        i2s_channel_write(txChan, buf, frames * 4, &written, pdMS_TO_TICKS(1000));
    if (rc != ESP_OK || written == 0) {
      logLine("# i2s write rc=0x%x (%s)", rc, esp_err_to_name(rc));
      return false;
    }
    played += written / 4;  // 2 ch * 16 bit
  }
  return true;
}

static bool playTone(uint32_t freqHz, uint32_t ms, uint32_t volumePct) {
  float phase = 0.0f;
  return playSegment(freqHz, ms, volumePct, &phase);
}

// Scene prompts used by reminder/command. Distinct patterns so the two
// reminder types are recognisable without any TTS/audio download.
struct ToneStep {
  uint16_t freq_hz;
  uint16_t ms;
};
static const ToneStep DRINK_PROMPT[] = {
    {880, 160}, {0, 60}, {1175, 220}, {0, 80}, {1568, 320}};
static const ToneStep POSTURE_PROMPT[] = {
    {988, 140}, {0, 70}, {988, 140}, {0, 70}, {784, 280}};

static bool playSequence(const ToneStep *steps, size_t count, uint32_t volumePct) {
  float phase = 0.0f;
  for (size_t i = 0; i < count; i++) {
    if (!playSegment(steps[i].freq_hz, steps[i].ms, volumePct, &phase)) {
      return false;
    }
  }
  return true;
}

static esp_err_t toneHandler(httpd_req_t *req) {
  bool ok = playTone(1000, 1000, 100);
  char buf[64];
  int n = snprintf(buf, sizeof(buf), "{\"tone\":1000,\"ms\":1000,\"ok\":%s}", ok ? "true" : "false");
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  return httpd_resp_send(req, buf, n);
}

static esp_err_t playHandler(httpd_req_t *req) {
  char query[128] = "";
  char scene[16] = "drink";
  char volumeBuf[8] = "60";
  if (httpd_req_get_url_query_str(req, query, sizeof(query)) == ESP_OK) {
    httpd_query_key_value(query, "scene", scene, sizeof(scene));
    httpd_query_key_value(query, "volume", volumeBuf, sizeof(volumeBuf));
  }
  long volume = atol(volumeBuf);
  if (volume < 0) {
    volume = 0;
  }
  if (volume > 100) {
    volume = 100;
  }

  bool ok = false;
  if (strcmp(scene, "drink") == 0) {
    ok = playSequence(DRINK_PROMPT, sizeof(DRINK_PROMPT) / sizeof(DRINK_PROMPT[0]), volume);
  } else if (strcmp(scene, "posture") == 0) {
    ok = playSequence(
        POSTURE_PROMPT, sizeof(POSTURE_PROMPT) / sizeof(POSTURE_PROMPT[0]), volume);
  } else {
    httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "scene must be drink|posture");
    return ESP_FAIL;
  }

  char buf[96];
  int n = snprintf(
      buf, sizeof(buf), "{\"scene\":\"%s\",\"volume\":%ld,\"ok\":%s}", scene, volume,
      ok ? "true" : "false");
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  return httpd_resp_send(req, buf, n);
}

// ---- /playurl: stream 16-bit PCM WAV from an HTTP URL into I2S ----
// Used by the lab bridge for TTS / pre-recorded voice clips. The device never
// stores audio; it downloads and plays in chunks.

static bool httpReadExact(esp_http_client_handle_t client, uint8_t *buf, size_t len) {
  size_t got = 0;
  while (got < len) {
    int n = esp_http_client_read(client, (char *)buf + got, (int)(len - got));
    if (n <= 0) {
      return false;
    }
    got += (size_t)n;
  }
  return true;
}

static bool httpSkipBytes(esp_http_client_handle_t client, uint32_t bytes) {
  uint8_t tmp[256];
  while (bytes > 0) {
    size_t n = bytes < sizeof(tmp) ? bytes : sizeof(tmp);
    if (!httpReadExact(client, tmp, n)) {
      return false;
    }
    bytes -= (uint32_t)n;
  }
  return true;
}

static uint16_t readU16(const uint8_t *p) {
  return (uint16_t)(p[0] | (p[1] << 8));
}

static uint32_t readU32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
         ((uint32_t)p[3] << 24);
}

static bool ensureI2sRate(uint32_t rateHz) {
  if (!txChan) {
    return false;
  }
  if (rateHz == i2sRate) {
    return true;
  }
  esp_err_t rc = i2s_channel_disable(txChan);
  if (rc == ESP_OK) {
    i2s_std_clk_config_t clk = I2S_STD_CLK_DEFAULT_CONFIG(rateHz);
    rc = i2s_channel_reconfig_std_clock(txChan, &clk);
  }
  if (rc == ESP_OK) {
    rc = i2s_channel_enable(txChan);
  }
  if (rc == ESP_OK) {
    i2sRate = rateHz;
    return true;
  }
  // Try to leave the channel usable at the previous rate.
  logLine("# i2s reconfig %u rc=0x%x (%s)", (unsigned)rateHz, rc, esp_err_to_name(rc));
  i2s_std_clk_config_t oldClk = I2S_STD_CLK_DEFAULT_CONFIG(i2sRate);
  i2s_channel_reconfig_std_clock(txChan, &oldClk);
  i2s_channel_enable(txChan);
  return false;
}

static bool streamWavData(
    esp_http_client_handle_t client, uint32_t dataBytes, uint16_t channels,
    uint32_t volumePct) {
  static uint8_t raw[2048];
  static int16_t outBuf[2048];  // 1024 frames stereo, worst case
  uint32_t remaining = dataBytes;
  while (remaining > 0) {
    size_t n = remaining < sizeof(raw) ? remaining : sizeof(raw);
    if (!httpReadExact(client, raw, n)) {
      return false;
    }
    remaining -= (uint32_t)n;

    size_t frames;
    if (channels == 1) {
      frames = n / 2;
      for (size_t i = 0; i < frames; i++) {
        int32_t s = (int32_t)(int16_t)readU16(&raw[2 * i]) * (int32_t)volumePct / 100;
        outBuf[2 * i] = (int16_t)s;
        outBuf[2 * i + 1] = (int16_t)s;
      }
    } else {
      frames = n / 4;
      for (size_t i = 0; i < frames * 2; i++) {
        int32_t s = (int32_t)(int16_t)readU16(&raw[2 * i]) * (int32_t)volumePct / 100;
        outBuf[i] = (int16_t)s;
      }
    }
    if (frames == 0) {
      continue;
    }
    size_t written = 0;
    esp_err_t rc = i2s_channel_write(
        txChan, outBuf, frames * 4, &written, pdMS_TO_TICKS(1000));
    if (rc != ESP_OK || written == 0) {
      logLine("# playurl i2s rc=0x%x (%s)", rc, esp_err_to_name(rc));
      return false;
    }
  }
  return true;
}

static bool playWavUrl(const char *url, uint32_t volumePct) {
  esp_http_client_config_t cfg = {};
  cfg.url = url;
  cfg.timeout_ms = 10000;
  cfg.buffer_size = 2048;
  esp_http_client_handle_t client = esp_http_client_init(&cfg);
  if (!client) {
    logLine("# playurl client init failed");
    return false;
  }

  bool ok = false;
  do {
    esp_err_t err = esp_http_client_open(client, 0);
    if (err != ESP_OK) {
      logLine("# playurl open rc=0x%x (%s)", err, esp_err_to_name(err));
      break;
    }
    esp_http_client_fetch_headers(client);
    int status = esp_http_client_get_status_code(client);
    if (status != 200) {
      logLine("# playurl http %d", status);
      break;
    }

    uint8_t hdr[12];
    if (!httpReadExact(client, hdr, sizeof(hdr)) || memcmp(hdr, "RIFF", 4) != 0 ||
        memcmp(hdr + 8, "WAVE", 4) != 0) {
      logLine("# playurl not a RIFF/WAVE body");
      break;
    }

    uint16_t format = 0;
    uint16_t channels = 0;
    uint16_t bits = 0;
    uint32_t rate = 0;
    uint32_t dataBytes = 0;
    bool haveFmt = false;
    bool haveData = false;

    while (true) {
      uint8_t chunk[8];
      if (!httpReadExact(client, chunk, sizeof(chunk))) {
        logLine("# playurl chunk eof");
        break;
      }
      uint32_t size = readU32(chunk + 4);
      uint32_t pad = size & 1;
      if (memcmp(chunk, "fmt ", 4) == 0) {
        if (size < 16) {
          break;
        }
        uint8_t fmt[16];
        if (!httpReadExact(client, fmt, sizeof(fmt))) {
          break;
        }
        format = readU16(fmt);
        channels = readU16(fmt + 2);
        rate = readU32(fmt + 4);
        bits = readU16(fmt + 14);
        if (!httpSkipBytes(client, size - 16 + pad)) {
          break;
        }
        haveFmt = true;
        logLine(
            "# playurl wav fmt=%u ch=%u rate=%u bits=%u", format, channels,
            (unsigned)rate, bits);
      } else if (memcmp(chunk, "data", 4) == 0) {
        dataBytes = size;
        haveData = true;
        break;
      } else if (!httpSkipBytes(client, size + pad)) {
        break;
      }
    }

    if (!haveFmt || !haveData || format != 1 || bits != 16 || channels < 1 ||
        channels > 2 || rate == 0) {
      logLine(
          "# playurl unsupported wav fmt=%u ch=%u bits=%u", format, channels, bits);
      break;
    }
    if (!ensureI2sRate(rate)) {
      break;
    }
    if (!streamWavData(client, dataBytes, channels, volumePct)) {
      break;
    }
    ok = true;
  } while (false);

  esp_http_client_close(client);
  esp_http_client_cleanup(client);
  return ok;
}

// Percent-decode an application/x-www-form-urlencoded value in place.
// The App / bridge URL-encode the `url` query value, so the raw query value
// arrives as "http%3A%2F%2F..."; without decoding the http:// check fails.
static int hexVal(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

static void urlDecodeInPlace(char *s) {
  char *r = s;
  char *w = s;
  while (*r) {
    if (*r == '%' && hexVal(r[1]) >= 0 && hexVal(r[2]) >= 0) {
      *w++ = (char)((hexVal(r[1]) << 4) | hexVal(r[2]));
      r += 3;
    } else if (*r == '+') {
      *w++ = ' ';
      r++;
    } else {
      *w++ = *r++;
    }
  }
  *w = '\0';
}

static esp_err_t playUrlHandler(httpd_req_t *req) {
  char query[384] = "";
  char url[256] = "";
  char volumeBuf[8] = "60";
  if (httpd_req_get_url_query_str(req, query, sizeof(query)) != ESP_OK ||
      httpd_query_key_value(query, "url", url, sizeof(url)) != ESP_OK) {
    httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "url required");
    return ESP_FAIL;
  }
  urlDecodeInPlace(url);
  httpd_query_key_value(query, "volume", volumeBuf, sizeof(volumeBuf));
  long volume = atol(volumeBuf);
  if (volume < 0) {
    volume = 0;
  }
  if (volume > 100) {
    volume = 100;
  }
  if (strncmp(url, "http://", 7) != 0) {
    httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "only http:// urls");
    return ESP_FAIL;
  }

  bool ok = playWavUrl(url, (uint32_t)volume);
  if (!ok) {
    httpd_resp_send_err(req, HTTPD_500_INTERNAL_SERVER_ERROR, "play failed");
    return ESP_FAIL;
  }
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  return httpd_resp_send(req, "{\"ok\":true}", HTTPD_RESP_USE_STRLEN);
}

static void startServer() {
  httpd_config_t config = HTTPD_DEFAULT_CONFIG();
  config.server_port = 80;
  config.max_uri_handlers = 10;
  // MJPEG keeps one socket busy for a long time; the default 5 s send timeout
  // would drop the stream between frames.
  config.send_wait_timeout = 10;

  httpd_uri_t indexUri = {.uri = "/", .method = HTTP_GET, .handler = indexHandler, .user_ctx = NULL};
  httpd_uri_t jpgUri = {.uri = "/jpg", .method = HTTP_GET, .handler = jpgHandler, .user_ctx = NULL};
  httpd_uri_t streamUri = {.uri = "/stream", .method = HTTP_GET, .handler = streamHandler, .user_ctx = NULL};
  httpd_uri_t statusUri = {.uri = "/status", .method = HTTP_GET, .handler = statusHandler, .user_ctx = NULL};
  httpd_uri_t toneUri = {.uri = "/tone", .method = HTTP_GET, .handler = toneHandler, .user_ctx = NULL};
  httpd_uri_t playUri = {.uri = "/play", .method = HTTP_GET, .handler = playHandler, .user_ctx = NULL};
  httpd_uri_t playUrlUri = {.uri = "/playurl", .method = HTTP_GET, .handler = playUrlHandler, .user_ctx = NULL};
  httpd_uri_t weightUri = {.uri = "/weight", .method = HTTP_GET, .handler = weightHandler, .user_ctx = NULL};
  httpd_uri_t tdsUri = {.uri = "/tds", .method = HTTP_GET, .handler = tdsHandler, .user_ctx = NULL};

  esp_err_t rc = httpd_start(&server, &config);
  if (rc != ESP_OK) {
    logLine("# http start rc=0x%x", rc);
    return;
  }
  httpd_register_uri_handler(server, &indexUri);
  httpd_register_uri_handler(server, &jpgUri);
  httpd_register_uri_handler(server, &streamUri);
  httpd_register_uri_handler(server, &statusUri);
  httpd_register_uri_handler(server, &toneUri);
  httpd_register_uri_handler(server, &playUri);
  httpd_register_uri_handler(server, &playUrlUri);
  httpd_register_uri_handler(server, &weightUri);
  httpd_register_uri_handler(server, &tdsUri);

  // Second HTTP server only for audio: /stream holds the main server's single
  // client slot while posture_lab is reading, so /playurl on port 80 would
  // queue behind it. Port 81 has its own task/sockets and stays responsive.
  httpd_config_t audioConfig = HTTPD_DEFAULT_CONFIG();
  audioConfig.server_port = 81;
  audioConfig.ctrl_port = config.ctrl_port + 1;
  audioConfig.max_uri_handlers = 8;
  audioConfig.send_wait_timeout = 10;
  if (httpd_start(&audioServer, &audioConfig) == ESP_OK) {
    httpd_register_uri_handler(audioServer, &toneUri);
    httpd_register_uri_handler(audioServer, &playUri);
    httpd_register_uri_handler(audioServer, &playUrlUri);
    httpd_register_uri_handler(audioServer, &weightUri);
    httpd_register_uri_handler(audioServer, &tdsUri);
    logLine("# audio http ready :81");
  } else {
    logLine("# audio http start failed");
  }

  if (WiFi.getMode() & WIFI_MODE_AP) {
    logLine("# http ready http://%s/", WiFi.softAPIP().toString().c_str());
  } else if (WiFi.status() == WL_CONNECTED) {
    logLine("# http ready http://%s/", WiFi.localIP().toString().c_str());
  } else {
    logLine("# http ready (no ip)");
  }
}

void setup() {
  Serial.begin(115200);
  Serial0.begin(115200);
  delay(300);
  logLine("# cam boot");

  // psramFound() is always true under CONFIG_SPIRAM_BOOT_INIT (the qio_opi
  // sdkconfig sets it), so ask the IDF driver for the real size instead.
  psramSize = esp_psram_get_size();
  logLine("psram: found=%d size=%u", psramSize ? 1 : 0, (unsigned)psramSize);

  if (!initCamera()) {
    return;  // no camera, no point in serving an empty stream
  }

  initI2s();  // optional: only needed for the /tone speaker test
  initHx711();
  initI2c();  // ADS1115/TDS; logs every device found on the bus
  loadProvisioningIdentity();
  connectWifi();
  startActivationIfProvisioned();
  startMqttIfProvisioned();
  // Advertise even when STA is already connected: the App writes WiFi at bind
  // time, and that must also work for a board that still has a compile-time
  // secrets.h SSID or a stale NVS entry.
  startBleProvisioning();
  startServer();
}

void loop() {
  static uint32_t seq = 0;
  static int64_t nextLogUs = 0;

  mqttTick();

  if (rebootAtMs != 0 && (int32_t)(millis() - rebootAtMs) >= 0) {
    logLine("# rebooting to apply wifi credentials");
    delay(50);
    ESP.restart();
  }

  if (streamActive) {
    // The stream handler owns the camera while a client is attached.
    delay(200);
    return;
  }
  int64_t nowUs = esp_timer_get_time();
  if (nowUs < nextLogUs) {
    delay(50);
    return;
  }
  nextLogUs = nowUs + 3000000;

  camera_fb_t *fb = esp_camera_fb_get();
  if (!fb) {
    logLine("JPEG: empty");
    return;
  }
  logLine("JPEG: %ux%u len=%u seq=%u", (unsigned)fb->width, (unsigned)fb->height, (unsigned)fb->len, (unsigned)++seq);
  esp_camera_fb_return(fb);
}
