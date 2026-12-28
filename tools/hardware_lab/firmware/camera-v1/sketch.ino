// camera-v1 — standalone ESP32-S3 camera board for the smart-bottle project.
//
// Stage 1 hardware: ESP32-S3-N16R8-CAM V2 (16 MB flash, 8 MB octal PSRAM)
// with an OV3660 or OV2640 FPC camera. The camera is its own Device: separate
// power, Wi-Fi, MQTT identity and OTA target. It only captures and serves
// JPEG frames — no scale, TDS, audio, reminder or command handling.
//
//   GET /        plain-text endpoint index
//   GET /jpg     one frame, image/jpeg
//   GET /stream  multipart/x-mixed-replace MJPEG
//   GET /status  JSON: model/fw_version/device_id/chip/wifi/rssi/psram/
//                camera_ready/sensor/frames/fps/...
//
// Camera pins default to the ESP32-S3-EYE mapping used by smart-bottle-s3.
// The new camera board has not been checked on the bench yet: verify the pin
// map and the FPC/3V3 supply against the actual hardware, then edit (or -D
// override) the PIN_* defines below. OV3660/OV2640 are auto-detected by
// esp32-camera; nothing is sensor-specific here. A missing or mis-detected
// camera never blocks Wi-Fi, BLE or MQTT: /jpg and /stream answer HTTP 503
// {"error":"camera_unavailable"} and /status reports camera_ready=false.
//
// Wi-Fi credentials live in NVS namespace "wifi" (keys ssid/pass), normally
// written by tools/provision because the App does not yet have a camera
// provisioning flow. When there are no usable credentials the board keeps the
// radio off and advertises BLE provisioning as "SB-CAM-XXXX" (same GATT
// service UUIDs as smart-bottle-s3). Unlike the old board there is no
// secrets.h fallback: NVS is the single source of Wi-Fi credentials.
//
// Factory NVS namespace "prov" (opened read-only here) carries device_id,
// mqtt_uri, mqtt_user, mqtt_pass, api_base and activation. Once Wi-Fi is up
// the board POSTs /api/v1/device/activate with model=camera-v1, then connects
// esp-mqtt with client_id=device_id and publishes on
// smartbottle/v1/devices/<device_id>/:
//   hello      each (re)connect: model/fw_version/chip/mac + ip/ssid/rssi
//   status     retained online state with ip/ssid/rssi/mac/fw_version/chip
//   heartbeat  every 30 s with the same network/identity fields
// LWT is the retained status {"online":false,"reason":"lwt"}. camera-v1 is a
// pure publisher in stage 1: it does not subscribe to command/reminder/
// settings/ota topics and does not implement on-device OTA.
//
// BLE provisioning protocol (ASCII lines written to the data characteristic):
//   SSID:<ssid>\nPASS:<password>\n   save to NVS, notify "saved", reboot
//   PING                              notify "pong"
//   RESET                             erase wifi ssid/pass, reboot
// Status notifications: idle / connected / ssid / saved / pong / reset /
// error:<reason>.
//
// Derived from tools/hardware_lab/firmware/smart-bottle-s3/sketch.ino
// (1.0.9) at HEAD 492ea0b, stripped down to camera + network + identity.

#include <Arduino.h>
#include <WiFi.h>
#include <Preferences.h>
#include <NimBLEDevice.h>
#include <math.h>
#include "esp_camera.h"
#include "esp_crt_bundle.h"
#include "esp_http_client.h"
#include "esp_http_server.h"
#include "esp_psram.h"
#include "esp_timer.h"
#include "freertos/semphr.h"
#include "mqtt_client.h"  // esp-mqtt from the Arduino core (supports ws:// URIs)

// ---------------------------------------------------------------------------
// Camera pin map — ASSUMPTION, not verified on the new camera board.
//
// Defaults are the ESP32-S3-EYE map that smart-bottle-s3 measured on the old
// integrated board. The replacement "ESP32-S3-N16R8 CAM V2" board must be
// checked against its schematic / silkscreen / FPC wiring before real frames
// are trusted. If the pinout differs, change only the PIN_* defaults below
// (or pass -DPIN_XCLK=... etc. as build_flags); the driver and every other
// subsystem are pin-agnostic. PWDN/RESET = -1 means "not wired"; set them if
// the new board drives them.
//
//   XCLK 15  SIOD 4  SIOC 5  VSYNC 6  HREF 7  PCLK 13
//   D0 11  D1 9  D2 8  D3 10  D4 12  D5 18  D6 17  D7 16
// ---------------------------------------------------------------------------
#ifndef PIN_XCLK
#define PIN_XCLK 15
#endif
#ifndef PIN_SIOD
#define PIN_SIOD 4
#endif
#ifndef PIN_SIOC
#define PIN_SIOC 5
#endif
#ifndef PIN_VSYNC
#define PIN_VSYNC 6
#endif
#ifndef PIN_HREF
#define PIN_HREF 7
#endif
#ifndef PIN_PCLK
#define PIN_PCLK 13
#endif
#ifndef PIN_D0
#define PIN_D0 11
#endif
#ifndef PIN_D1
#define PIN_D1 9
#endif
#ifndef PIN_D2
#define PIN_D2 8
#endif
#ifndef PIN_D3
#define PIN_D3 10
#endif
#ifndef PIN_D4
#define PIN_D4 12
#endif
#ifndef PIN_D5
#define PIN_D5 18
#endif
#ifndef PIN_D6
#define PIN_D6 17
#endif
#ifndef PIN_D7
#define PIN_D7 16
#endif
#ifndef PIN_PWDN
#define PIN_PWDN -1
#endif
#ifndef PIN_RESET
#define PIN_RESET -1
#endif
// XCLK 20 MHz: the old board's SCCB only answered from 2 MHz up. Lower it only
// if the new camera module needs it (see README troubleshooting).
#ifndef CAMERA_XCLK_HZ
#define CAMERA_XCLK_HZ 20000000
#endif
// The old EYE module is mounted upside down and needs a vertical flip. Set
// CAMERA_VFLIP=0 (build flag or here) if the new board is already upright.
#ifndef CAMERA_VFLIP
#define CAMERA_VFLIP 1
#endif

#define PART_BOUNDARY "123456789000000000000987654321"
#define FW_VERSION "1.0.2"
#define MODEL "camera-v1"
#define CHIP "esp32s3"
#ifndef MQTT_HEARTBEAT_INTERVAL_MS
#define MQTT_HEARTBEAT_INTERVAL_MS 30000UL
#endif

// BLE Wi-Fi provisioning — same service/characteristic UUIDs as the old board
// and the App's ProvisioningProtocol; only the advertised name differs.
#define PROV_SERVICE_UUID "6f2a0001-7a3c-4e2b-9c5d-1a2b3c4d5e6f"
#define PROV_DATA_UUID "6f2a0002-7a3c-4e2b-9c5d-1a2b3c4d5e6f"
#define PROV_STATUS_UUID "6f2a0003-7a3c-4e2b-9c5d-1a2b3c4d5e6f"
#define PROV_INFO_UUID "6f2a0004-7a3c-4e2b-9c5d-1a2b3c4d5e6f"

static const char *STREAM_CONTENT_TYPE = "multipart/x-mixed-replace;boundary=" PART_BOUNDARY;
static const char *STREAM_BOUNDARY = "\r\n--" PART_BOUNDARY "\r\n";
static const char *STREAM_PART = "Content-Type: image/jpeg\r\nContent-Length: %u\r\n\r\n";

static httpd_handle_t server = NULL;
static SemaphoreHandle_t cameraLock = NULL;
static bool cameraReady = false;
static size_t psramSize = 0;
static const char *cameraSensorName = "none";
static uint32_t framesServed = 0;
static volatile bool streamActive = false;
static float streamFps = 0.0f;

static void logLine(const char *fmt, ...) {
  char buf[192];
  va_list args;
  va_start(args, fmt);
  vsnprintf(buf, sizeof(buf), fmt, args);
  va_end(args);
  Serial.println(buf);
  // Also mirror to UART0 so a CH343 USB-UART port shows the '#' logs (the
  // camera-v1 board normally uses the native USB CDC port instead).
  Serial0.println(buf);
}

static const char *sensorNameForPid(int pid) {
  switch (pid) {
    case OV2640_PID:
      return "ov2640";
    case OV3660_PID:
      return "ov3660";
    case OV5640_PID:
      return "ov5640";
    default:
      return "unknown";
  }
}

// Bring up whichever JPEG sensor is attached (OV3660 and OV2640 are both
// compiled into the framework's esp32-camera). A failure here is not fatal:
// the caller keeps networking, BLE provisioning and MQTT alive.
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
  config.xclk_freq_hz = CAMERA_XCLK_HZ;
  config.pixel_format = PIXFORMAT_JPEG;
  // VGA + double buffering when PSRAM is present; QVGA + one DRAM frame as a
  // fallback so a board with the wrong memory_type still boots and serves.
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
  if (!sensor) {
    logLine("# camera sensor missing after init");
    cameraSensorName = "unknown";
    return false;
  }
  cameraSensorName = sensorNameForPid(sensor->id.PID);
#if CAMERA_VFLIP
  sensor->set_vflip(sensor, 1);
#endif
  logLine("# cam init rc=0 (ESP_OK) sensor=%s pid=0x%04x size=%s",
          cameraSensorName, (unsigned)sensor->id.PID,
          sensor->status.framesize == FRAMESIZE_VGA ? "640x480" : "320x240");
  logLine("sensor: pid=0x%04x ver=0x%02x midh=0x%02x midl=0x%02x addr=0x%02x",
          (unsigned)sensor->id.PID, (unsigned)sensor->id.VER,
          (unsigned)sensor->id.MIDH, (unsigned)sensor->id.MIDL,
          (unsigned)sensor->slv_addr);
  return true;
}

// ---------------------------------------------------------------------------
// Wi-Fi STA + BLE provisioning helpers
// ---------------------------------------------------------------------------
static Preferences wifiPrefs;
static String wifiSsid;
static String wifiPass;
static bool wifiStaConnected = false;

// Onboard WS2812 RGB is GPIO48 on ESP32-S3-CAM-V2. A tiny FreeRTOS task keeps
// the animation alive while setup() blocks on the (up to ~10 s) WiFi connect.
//   - boot / waiting for WiFi / WiFi not connected: rainbow marquee
//   - WiFi STA connected: slow green breathing
// The hardware ON LED stays on whenever the board is powered; TX/RX LEDs on
// the CH340K side blink during UART flashing and are not GPIO-controlled.
static volatile bool statusLedWifiOnline = false;

static void statusLedTask(void *) {
  for (;;) {
    const uint32_t now = millis();
    if (statusLedWifiOnline) {
      const float phase = (float)(now % 3000) / 3000.0f * 6.2831853f;
      const uint8_t green = (uint8_t)(10.0f + 38.0f * (0.5f + 0.5f * sinf(phase)));
      rgbLedWrite(48, 0, green, 0);
      vTaskDelay(pdMS_TO_TICKS(40));
    } else {
      const float t = (float)now / 1000.0f * 3.0f;
      const uint8_t red = (uint8_t)(48.0f * (0.5f + 0.5f * sinf(t)));
      const uint8_t green = (uint8_t)(48.0f * (0.5f + 0.5f * sinf(t + 2.0943951f)));
      const uint8_t blue = (uint8_t)(48.0f * (0.5f + 0.5f * sinf(t + 4.1887902f)));
      rgbLedWrite(48, red, green, blue);
      vTaskDelay(pdMS_TO_TICKS(40));
    }
  }
}

// NVS is the only source of Wi-Fi credentials. The old prototype's secrets.h
// fallback is intentionally dropped: the factory provisioning task (or BLE)
// must write wifi/ssid|pass, so a stale compile-time SSID can never override
// what is actually provisioned.
static void loadWifiCredentials() {
  wifiPrefs.begin("wifi", false);
  wifiSsid = wifiPrefs.getString("ssid", "");
  wifiPass = wifiPrefs.getString("pass", "");
  if (wifiSsid.length() > 0) {
    logLine("# wifi creds from nvs ssid=%s", wifiSsid.c_str());
  } else {
    logLine("# wifi creds missing (waiting for provision task or BLE pairing)");
  }
}

static bool connectSta() {
  if (wifiSsid.length() == 0) {
    return false;
  }
  // Bring up netif/lwIP even if association later fails.
  WiFi.mode(WIFI_STA);
#ifdef WIFI_CHANNEL
  WiFi.begin(wifiSsid.c_str(), wifiPass.c_str(), WIFI_CHANNEL);
#else
  WiFi.begin(wifiSsid.c_str(), wifiPass.c_str());
#endif
  WiFi.setSleep(true);  // Save idle radio power; association still needs peak current.
  for (int i = 0; i < 40 && WiFi.status() != WL_CONNECTED; i++) {
    delay(250);
  }
  if (WiFi.status() == WL_CONNECTED) {
    logLine("# wifi sta ip=%s rssi=%d", WiFi.localIP().toString().c_str(), WiFi.RSSI());
    return true;
  }
  logLine("# wifi association timed out");
  return false;
}

static void connectWifi() {
  loadWifiCredentials();
  if (connectSta()) {
    wifiStaConnected = true;
    return;
  }
  // No usable credentials / association failed: keep the radio off while
  // waiting for BLE provisioning (no SoftAP and no repeating active scan).
  // Consequence: if the router is down during boot, the board waits in BLE
  // until it is re-provisioned or power-cycled.
  if (WiFi.getMode() != WIFI_MODE_NULL) WiFi.mode(WIFI_OFF);
  logLine("# WiFi off; waiting for BLE provisioning");
}

// Runtime Wi-Fi recovery. Arduino-ESP32 normally reconnects on its own; this
// watchdog covers a missed reconnect while the station is still configured.
static void wifiTick() {
  if (wifiSsid.length() == 0 || WiFi.getMode() != WIFI_MODE_STA ||
      WiFi.status() == WL_CONNECTED) {
    return;
  }
  static unsigned long lastAttemptMs = 0;
  unsigned long now = millis();
  if (lastAttemptMs != 0 && (unsigned long)(now - lastAttemptMs) < 10000UL) {
    return;
  }
  lastAttemptMs = now;
  logLine("# wifi reconnect attempt");
  WiFi.reconnect();
}

// ---------------------------------------------------------------------------
// Provisioning identity + activation callback
//
// Factory NVS (namespace "prov", written by tools/provision) carries the
// one-device-one-secret identity:
//   device_id, mqtt_user, mqtt_pass, mqtt_uri, api_base, activation
// After Wi-Fi comes up the firmware POSTs the identity to
// /api/v1/device/activate with model=camera-v1 and then connects MQTT for
// hello/status/heartbeat/LWT reporting (see below). Only presence flags are
// printed; the token and password stay secret.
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
                "\",\"fw_version\":\"" FW_VERSION "\",\"model\":\"" MODEL "\"}";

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
    logLine("# activated device_id=%s model=%s status=%d", provDeviceId.c_str(),
            MODEL, status);
    return true;
  }
  logLine("# activate failed device_id=%s err=%d status=%d",
          provDeviceId.c_str(), (int)err, status);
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
  xTaskCreate(activationTask, "cam-activate", 8192, nullptr, 1, nullptr);
}

// ---------------------------------------------------------------------------
// IoT MQTT reporting (hello / status / heartbeat / retained LWT)
//
// Broker ACL scopes the device client to smartbottle/v1/devices/%c/#, so the
// client id MUST equal device_id. `prov/mqtt_uri` may be ws://...:8080/mqtt
// (gateway WebSocket) or mqtt://...:1883. Losing the connection triggers the
// broker's retained "status online=false reason=lwt" automatically.
//
// camera-v1 never subscribes to command/reminder/settings/ota topics. It has
// no sensors, so heartbeat carries only identity + network + heap values.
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
  bool sta = WiFi.status() == WL_CONNECTED;
  String payload;
  payload.reserve(384);
  payload += "{\"v\":1,\"type\":\"hello\",\"device_id\":\"";
  payload += jsonEscape(provDeviceId);
  payload += "\",\"model\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION
             "\",\"chip\":\"" CHIP "\",\"mac\":\"";
  payload += jsonEscape(WiFi.macAddress());
  payload += "\",\"ip\":\"";
  payload += jsonEscape(sta ? WiFi.localIP().toString() : String(""));
  payload += "\",\"ssid\":\"";
  payload += jsonEscape(sta ? WiFi.SSID() : String(""));
  payload += "\",\"rssi_dbm\":";
  payload += String(sta ? WiFi.RSSI() : -127);
  payload += "}";
  if (publishMqtt("hello", payload, false) < 0) {
    logLine("# mqtt hello enqueue failed");
  }
}

static void sendMqttStatus(bool online, const char *reason) {
  bool sta = WiFi.status() == WL_CONNECTED;
  String payload;
  payload.reserve(448);
  payload += "{\"v\":1,\"type\":\"status\",\"device_id\":\"";
  payload += jsonEscape(provDeviceId);
  payload += "\",\"online\":";
  payload += online ? "true" : "false";
  payload += ",\"model\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION "\"";
  payload += ",\"chip\":\"" CHIP "\",\"mac\":\"";
  payload += jsonEscape(WiFi.macAddress());
  payload += "\",\"rssi_dbm\":";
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

static void sendMqttHeartbeat() {
  bool sta = WiFi.status() == WL_CONNECTED;
  String payload;
  payload.reserve(448);
  payload += "{\"v\":1,\"type\":\"heartbeat\",\"device_id\":\"";
  payload += jsonEscape(provDeviceId);
  payload += "\",\"model\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION "\"";
  payload += ",\"chip\":\"" CHIP "\",\"mac\":\"";
  payload += jsonEscape(WiFi.macAddress());
  payload += "\",\"rssi_dbm\":";
  payload += String(sta ? WiFi.RSSI() : -127);
  payload += ",\"ip\":\"";
  payload += jsonEscape(sta ? WiFi.localIP().toString() : String(""));
  payload += "\",\"ssid\":\"";
  payload += jsonEscape(sta ? WiFi.SSID() : String(""));
  payload += "\",\"uptime_s\":";
  payload += String((unsigned long)(millis() / 1000UL));
  payload += ",\"free_heap_bytes\":";
  payload += String((unsigned long)ESP.getFreeHeap());
  payload += "}";
  if (publishMqtt("heartbeat", payload, false) < 0) {
    logLine("# mqtt heartbeat enqueue failed");
  } else {
    logLine("# mqtt heartbeat ip=%s rssi=%d",
            sta ? WiFi.localIP().toString().c_str() : "-",
            sta ? WiFi.RSSI() : -127);
  }
}

static void mqttEventHandler(void *, esp_event_base_t, int32_t eventId,
                             void *eventData) {
  (void)eventData;
  switch (static_cast<esp_mqtt_event_id_t>(eventId)) {
    case MQTT_EVENT_CONNECTED:
      mqttConnected = true;
      mqttJustConnected = true;
      logLine("# mqtt connected device_id=%s (no subscriptions; camera-v1 has no commands)",
              provDeviceId.c_str());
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
            provMqttUri.length() > 0 ? 1 : 0,
            provMqttPass.length() > 0 ? 1 : 0);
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
  cfg.buffer.size = 2048;
  cfg.buffer.out_size = 1024;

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

// Called from loop() BEFORE the streamActive / cameraReady early-returns so
// the retained online status and periodic heartbeat keep flowing while a
// client is reading /stream or when the camera never initialized.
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
// BLE Wi-Fi provisioning
//
// Same GATT layout as smart-bottle-s3 (the App's ProvisioningProtocol), with
// the advertised name changed to SB-CAM-XXXX (last 4 hex digits of the eFuse
// MAC). The App does not have a camera provisioning flow yet; this path is
// kept for manual/lab use. BLE is only started when Wi-Fi is NOT connected at
// boot: keeping BLE advertising alongside an active Wi-Fi STA forces BT/Wi-Fi
// coexistence modem sleep (~1 s RTT spikes and /jpg stalls on the old board).
// Re-provisioning while online therefore means erasing/reflash or BLE when
// the board cannot associate.
// ---------------------------------------------------------------------------
static bool bleStarted = false;
static char bleDeviceName[16] = "SB-CAM";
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
  info += "\",\"model\":\"" MODEL "\",\"fw\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION
          "\",\"chip\":\"" CHIP "\",\"state\":\"";
  info += (WiFi.status() == WL_CONNECTED) ? "sta" : "ble";
  if (provDeviceId.length() > 0) {
    info += "\",\"device_id\":\"";
    info += jsonEscape(provDeviceId);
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
  } else if (line.startsWith("API:")) {
    String next = line.substring(4);
    if (next.length() == 0 || next.length() > 160) {
      setProvStatus("error:bad api");
    } else {
      provApiBase = next;
      if (provPrefs.begin("prov", false)) {
        provPrefs.putString("api_base", provApiBase);
        provPrefs.end();
      }
    }
  } else if (line.startsWith("MQTT:")) {
    String next = line.substring(5);
    if (next.length() == 0 || next.length() > 160) {
      setProvStatus("error:bad mqtt");
    } else {
      provMqttUri = next;
      if (provPrefs.begin("prov", false)) {
        provPrefs.putString("mqtt_uri", provMqttUri);
        provPrefs.end();
      }
    }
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
    logLine("# ble client connected");
    if (rebootAtMs == 0) {
      setProvStatus("connected");
    }
  }

  void onDisconnect(NimBLEServer *, NimBLEConnInfo &, int reason) override {
    provLine = "";
    logLine("# ble client disconnected reason=%d", reason);
  }
};

static void startBleProvisioning() {
  if (bleStarted) {
    return;
  }
  // eFuse MAC suffix is unique per board and stays stable across reboots.
  snprintf(bleDeviceName, sizeof(bleDeviceName), "SB-CAM-%04X",
           (unsigned)(ESP.getEfuseMac() & 0xFFFF));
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

  // NimBLE 2.6 starts the GATT server (and all its services) from
  // NimBLEAdvertising::start() below; NimBLEService::start() is a deprecated
  // no-op there, so it is intentionally not called.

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

// ---------------------------------------------------------------------------
// HTTP server (port 80): /, /jpg, /stream, /status
//
// httpd serves one request at a time on one task, so a /stream client blocks
// /jpg and /status until it disconnects (same as the old board). The backend
// live-view path polls /jpg and never holds /stream open.
// ---------------------------------------------------------------------------
static esp_err_t sendJsonError(httpd_req_t *req, const char *status,
                               const char *body) {
  httpd_resp_set_status(req, status);
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  return httpd_resp_sendstr(req, body);
}

static esp_err_t cameraUnavailable(httpd_req_t *req) {
  return sendJsonError(req, "503 Service Unavailable",
                       "{\"error\":\"camera_unavailable\"}");
}

static esp_err_t jpgHandler(httpd_req_t *req) {
  if (!cameraReady) return cameraUnavailable(req);
  if (cameraLock != NULL) xSemaphoreTake(cameraLock, portMAX_DELAY);
  camera_fb_t *fb = esp_camera_fb_get();
  if (!fb) {
    if (cameraLock != NULL) xSemaphoreGive(cameraLock);
    logLine("JPEG: empty");
    // Camera initialized but this capture failed: the backend maps a 503
    // without "camera_unavailable" to frame_failed (not camera_unavailable).
    return sendJsonError(req, "503 Service Unavailable",
                         "{\"error\":\"frame_failed\"}");
  }
  httpd_resp_set_type(req, "image/jpeg");
  httpd_resp_set_hdr(req, "Content-Disposition", "inline; filename=capture.jpg");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  httpd_resp_set_hdr(req, "Connection", "close");
  esp_err_t res = httpd_resp_send(req, (const char *)fb->buf, fb->len);
  esp_camera_fb_return(fb);
  if (cameraLock != NULL) xSemaphoreGive(cameraLock);
  if (res == ESP_OK) {
    framesServed++;
  }
  return res;
}

static esp_err_t streamHandler(httpd_req_t *req) {
  if (!cameraReady) return cameraUnavailable(req);
  esp_err_t res = httpd_resp_set_type(req, STREAM_CONTENT_TYPE);
  if (res != ESP_OK) {
    return res;
  }
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");

  streamActive = true;
  int64_t lastFrameUs = 0;
  char partBuf[96];

  while (true) {
    if (cameraLock != NULL) xSemaphoreTake(cameraLock, portMAX_DELAY);
    camera_fb_t *fb = esp_camera_fb_get();
    if (!fb) {
      if (cameraLock != NULL) xSemaphoreGive(cameraLock);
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
    if (cameraLock != NULL) xSemaphoreGive(cameraLock);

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
  // "wifi" keeps the old board's meaning: the station IP string. App probing
  // compares model/device_id from this JSON, and tests expect a string here.
  String ip = "";
  int rssi = 0;
  if (WiFi.status() == WL_CONNECTED) {
    ip = WiFi.localIP().toString();
    rssi = WiFi.RSSI();
  }
  String payload;
  payload.reserve(384);
  payload += "{\"model\":\"" MODEL "\",\"fw_version\":\"" FW_VERSION
             "\",\"device_id\":\"";
  payload += jsonEscape(provDeviceId);
  payload += "\",\"chip\":\"" CHIP "\",\"wifi\":\"";
  payload += jsonEscape(ip);
  payload += "\",\"rssi\":";
  payload += String(rssi);
  payload += ",\"psram\":";
  payload += String((unsigned long)psramSize);
  payload += ",\"camera_ready\":";
  payload += cameraReady ? "true" : "false";
  payload += ",\"sensor\":\"";
  payload += cameraSensorName;
  payload += "\",\"frames\":";
  payload += String((unsigned long)framesServed);
  payload += ",\"fps\":";
  payload += String(streamFps, 1);
  payload += ",\"uptime_s\":";
  payload += String((unsigned long)(millis() / 1000UL));
  payload += ",\"mac\":\"";
  payload += jsonEscape(WiFi.macAddress());
  payload += "\"}";
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  httpd_resp_set_hdr(req, "Connection", "close");
  return httpd_resp_send(req, payload.c_str(), payload.length());
}

static esp_err_t indexHandler(httpd_req_t *req) {
  httpd_resp_set_type(req, "text/plain");
  return httpd_resp_send(
      req,
      "camera-v1 " FW_VERSION "\n"
      "/jpg     one frame (image/jpeg)\n"
      "/stream  MJPEG (multipart/x-mixed-replace)\n"
      "/status  JSON status\n"
      "camera failure: /jpg and /stream return 503 camera_unavailable\n",
      HTTPD_RESP_USE_STRLEN);
}

static void startServer() {
  httpd_config_t config = HTTPD_DEFAULT_CONFIG();
  config.server_port = 80;
  config.max_uri_handlers = 6;
  config.lru_purge_enable = true;
  config.recv_wait_timeout = 3;
  config.send_wait_timeout = 5;

  httpd_uri_t indexUri = {.uri = "/", .method = HTTP_GET, .handler = indexHandler, .user_ctx = NULL};
  httpd_uri_t jpgUri = {.uri = "/jpg", .method = HTTP_GET, .handler = jpgHandler, .user_ctx = NULL};
  httpd_uri_t streamUri = {.uri = "/stream", .method = HTTP_GET, .handler = streamHandler, .user_ctx = NULL};
  httpd_uri_t statusUri = {.uri = "/status", .method = HTTP_GET, .handler = statusHandler, .user_ctx = NULL};

  esp_err_t rc = httpd_start(&server, &config);
  if (rc != ESP_OK) {
    logLine("# http start rc=0x%x", rc);
    return;
  }
  httpd_register_uri_handler(server, &indexUri);
  httpd_register_uri_handler(server, &jpgUri);
  httpd_register_uri_handler(server, &streamUri);
  httpd_register_uri_handler(server, &statusUri);

  if (WiFi.status() == WL_CONNECTED) {
    logLine("# http ready http://%s/", WiFi.localIP().toString().c_str());
  } else {
    logLine("# http ready (no ip)");
  }
}

void setup() {
  Serial.begin(115200);
  Serial0.begin(115200);
  delay(300);
  logLine("# camera-v1 boot fw=" FW_VERSION " model=" MODEL);
  xTaskCreate(statusLedTask, "status_led", 2048, nullptr, 1, nullptr);
  cameraLock = xSemaphoreCreateMutex();

  // psramFound() is always true under CONFIG_SPIRAM_BOOT_INIT, so ask the
  // IDF driver for the real size instead.
  psramSize = esp_psram_get_size();
  logLine("psram: found=%d size=%u", psramSize ? 1 : 0, (unsigned)psramSize);

  cameraReady = cameraLock != NULL && initCamera();
  if (!cameraReady) {
    logLine("# camera unavailable; network/BLE/MQTT keep running, /jpg and /stream return 503");
  }
  logLine("# fw=%s camera=%d sensor=%s", FW_VERSION, cameraReady ? 1 : 0,
          cameraSensorName);

  loadProvisioningIdentity();
  connectWifi();
  startActivationIfProvisioned();
  startMqttIfProvisioned();

  // Keep BLE discoverable also while online so the App can update WiFi +
  // backend endpoints without reflashing the camera. The App only connects
  // when the user opens the WiFi reconfiguration flow.
  startBleProvisioning();

  // No HTTP listener until a network interface exists (Wi-Fi STA only here).
  if (wifiStaConnected) startServer();
}

void loop() {
  static uint32_t seq = 0;
  static int64_t nextLogUs = 0;

  wifiTick();
  mqttTick();
  statusLedWifiOnline = (WiFi.status() == WL_CONNECTED);

  if (rebootAtMs != 0 && (int32_t)(millis() - rebootAtMs) >= 0) {
    logLine("# rebooting to apply wifi credentials");
    delay(50);
    ESP.restart();
  }

  // Camera failure never stops the network/heartbeat path above.
  if (!cameraReady) {
    delay(50);
    return;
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

  // Periodic liveness capture: logs one JPEG line every 3 s while idle.
  // Frames served over HTTP are counted separately in framesServed.
  if (cameraLock != NULL) xSemaphoreTake(cameraLock, portMAX_DELAY);
  camera_fb_t *fb = esp_camera_fb_get();
  if (!fb) {
    if (cameraLock != NULL) xSemaphoreGive(cameraLock);
    logLine("JPEG: empty");
    return;
  }
  logLine("JPEG: %ux%u len=%u seq=%u", (unsigned)fb->width, (unsigned)fb->height,
          (unsigned)fb->len, (unsigned)++seq);
  esp_camera_fb_return(fb);
  if (cameraLock != NULL) xSemaphoreGive(cameraLock);
}
