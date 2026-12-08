// Smart Bottle Hardware Lab — ESP32-S3 desktop dock
// Wokwi: board-esp32-s3-devkitc-1 + HX711 + SSD1306 + DS18B20 + pots + HC-SR04
// Real breadboard: same sketch, set USE_ADS1115=1 and wire ADS1115 AIN1/AIN2.
//
// Serial protocol (one JSON per line, prefixed with SBJSON:):
//   hello / status / heartbeat / telemetry
// The bridge (`sb-sim bridge`) maps these to MQTT; that path always works.
//
// Direct Wi-Fi MQTT (plan B): if a local `secrets.h` exists, the firmware also
// connects to the broker itself. `MQTT_URI` accepts `ws://host:8080/mqtt`
// (Wokwi / public gateway, MQTT over WebSocket) or `mqtt://host:1883` (LAN).
// The client id is the device id because the broker scopes device topics with %c.

#include <Arduino.h>
#include <esp_system.h>
#include <math.h>
#include <string.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <HX711.h>
#include <OneWire.h>
#include <DallasTemperature.h>

#ifndef USE_ADS1115
#define USE_ADS1115 0  // Wokwi: 0 (pots on ESP32 ADC); breadboard: 1 (ADS1115 AIN1/AIN2)
#endif

// Direct Wi-Fi MQTT turns on automatically when secrets.h sits next to the
// sketch: Wokwi for VS Code, a real board, or a Wokwi web project that added
// the file. The shared wokwi.com project deliberately ships only sketch.ino +
// diagram.json, because a web project's files are public and the device
// credential would be readable by anyone; it keeps using the serial bridge.
#ifndef USE_WIFI_MQTT
#if __has_include("secrets.h")
#define USE_WIFI_MQTT 1
#else
#define USE_WIFI_MQTT 0
#endif
#endif

#if USE_ADS1115
#include <Adafruit_ADS1X15.h>
Adafruit_ADS1115 ads;
#endif

#if USE_WIFI_MQTT
#include <WiFi.h>
#include "mqtt_client.h"  // esp-mqtt from the Arduino core (supports ws:// URIs)
#include "secrets.h"
#endif

#define MODEL "desk-dock-s3"
#define CHIP "esp32s3"
#define FW_VERSION "0.2.0"
#define DEFAULT_DEVICE_ID "wokwi-dock-01"
#define DEVICE_NAME "Wokwi Desk Dock"

#define PIN_I2C_SDA 4
#define PIN_I2C_SCL 5
#define PIN_DS18B20 6
#define PIN_HX_DT 7
#define PIN_HX_SCK 8
#define PIN_TRIG 9
#define PIN_ECHO 10
#define PIN_BUZZER 12
#define PIN_BUTTON 13
#define PIN_LED 14
#define PIN_TDS_ADC 1
#define PIN_TURBIDITY_ADC 2

#define SCREEN_WIDTH 128
#define SCREEN_HEIGHT 64
#define OLED_ADDR 0x3C

#ifndef HEARTBEAT_INTERVAL_MS
#define HEARTBEAT_INTERVAL_MS 30000UL
#endif

Adafruit_SSD1306 display(SCREEN_WIDTH, SCREEN_HEIGHT, &Wire, -1);
HX711 scale;
OneWire oneWire(PIN_DS18B20);
DallasTemperature sensors(&oneWire);

bool displayReady = false;
bool ledOn = false;
unsigned long lastHeartbeatMs = 0;
unsigned long lastTelemetryMs = 0;
float lastWeightG = 0.0f;
float lastTempC = NAN;
int lastTdsPpm = 0;
float lastTurbidityNtu = 0.0f;
float lastDistanceCm = 0.0f;
float stableWeightG = 0.0f;
float baselineWeightG = 0.0f;
unsigned long lastWeightChangeMs = 0;
bool baselineReady = false;
unsigned long drinkSeq = 0;
uint32_t bootNonce = 0;

const char *deviceId() {
#if USE_WIFI_MQTT
  return DEVICE_ID;
#else
  return DEFAULT_DEVICE_ID;
#endif
}

void logLine(const char *text) {
  Serial.println(text);
  Serial0.println(text);
}

#if USE_WIFI_MQTT
esp_mqtt_client_handle_t mqttClient = nullptr;
volatile bool mqttConnected = false;
volatile bool mqttJustConnected = false;

const char *wifiSsid() {
  static char buf[33];
  if (WiFi.status() != WL_CONNECTED) {
    return "";
  }
  snprintf(buf, sizeof(buf), "%s", WiFi.SSID().c_str());
  return buf;
}

const char *wifiIp() {
  static char buf[20];
  if (WiFi.status() != WL_CONNECTED) {
    return "";
  }
  snprintf(buf, sizeof(buf), "%s", WiFi.localIP().toString().c_str());
  return buf;
}

int wifiRssi() { return WiFi.status() == WL_CONNECTED ? WiFi.RSSI() : 0; }

// Tiny helper for the two string fields we send back (task_id/request_id/type).
String jsonField(const String &json, const char *key) {
  String needle = String("\"") + key + "\":\"";
  int idx = json.indexOf(needle);
  if (idx < 0) {
    return String();
  }
  int start = idx + needle.length();
  int end = json.indexOf('"', start);
  return end > start ? json.substring(start, end) : String();
}

// The broker scopes the device role to smartbottle/v1/devices/%c/#, so the
// client id must equal the device id. Runs on the main loop or on the esp-mqtt
// task (ota/result), so the topic buffer stays local.
int publishMqtt(const char *suffix, const char *json, bool retain) {
  if (mqttClient == nullptr || !mqttConnected) {
    return -1;
  }
  char topic[128];
  snprintf(topic, sizeof(topic), "smartbottle/v1/devices/%s/%s", deviceId(), suffix);
  // enqueue() is non-blocking; publish() can block the loop for up to 10 s.
  return esp_mqtt_client_enqueue(mqttClient, topic, json, 0, 1, retain, false);
}

void handleIncoming(esp_mqtt_event_handle_t event) {
  if (event->data == nullptr || event->data_len <= 0) {
    return;
  }
  const String payload(event->data, event->data_len);
  const String topic(event->topic, event->topic_len);
  if (topic.endsWith("/ota/command")) {
    // No OTA implementation here: reject quickly instead of leaving the task
    // pending for 30 minutes (same behaviour as sb-sim bridge).
    String taskId = jsonField(payload, "task_id");
    if (taskId.isEmpty()) {
      return;
    }
    char buf[320];
    snprintf(
        buf,
        sizeof(buf),
        "{\"v\":1,\"device_id\":\"%s\",\"task_id\":\"%s\",\"attempt\":1,"
        "\"state\":\"failed\",\"error_code\":\"ota_unsupported\","
        "\"error_message\":\"Wokwi firmware does not implement OTA\"}",
        deviceId(), taskId.c_str());
    publishMqtt("ota/result", buf, false);
    logLine("# ota command rejected");
  } else if (topic.endsWith("/command")) {
    // App commands need real sensor semantics; answer instead of letting the
    // backend wait for its timeout.
    String requestId = jsonField(payload, "request_id");
    String kind = jsonField(payload, "type");
    if (requestId.isEmpty()) {
      return;
    }
    char buf[256];
    snprintf(
        buf,
        sizeof(buf),
        "{\"v\":1,\"device_id\":\"%s\",\"request_id\":\"%s\",\"type\":\"%s\","
        "\"ok\":false,\"error\":\"unsupported_command\"}",
        deviceId(), requestId.c_str(), kind.c_str());
    publishMqtt("command/result", buf, false);
    logLine("# command rejected");
  }
}

void mqttEventHandler(void *, esp_event_base_t, int32_t eventId, void *eventData) {
  auto event = static_cast<esp_mqtt_event_handle_t>(eventData);
  switch (static_cast<esp_mqtt_event_id_t>(eventId)) {
    case MQTT_EVENT_CONNECTED: {
      mqttConnected = true;
      mqttJustConnected = true;
      logLine("# direct MQTT connected");
      // Subscribe from the event callback: esp-mqtt serialises these calls.
      char topic[128];
      snprintf(topic, sizeof(topic), "smartbottle/v1/devices/%s/ota/command", deviceId());
      esp_mqtt_client_subscribe(mqttClient, topic, 1);
      snprintf(topic, sizeof(topic), "smartbottle/v1/devices/%s/command", deviceId());
      esp_mqtt_client_subscribe(mqttClient, topic, 1);
      break;
    }
    case MQTT_EVENT_DISCONNECTED:
      mqttConnected = false;
      logLine("# direct MQTT disconnected");
      break;
    case MQTT_EVENT_DATA:
      handleIncoming(event);
      break;
    case MQTT_EVENT_ERROR:
      logLine("# direct MQTT error");
      break;
    default:
      break;
  }
}

void connectWifi() {
  if (WiFi.status() == WL_CONNECTED) {
    return;
  }
#ifdef WIFI_CHANNEL
  // Wokwi-GUEST lives on channel 6; giving the channel skips the scan (~4 s).
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD, WIFI_CHANNEL);
#else
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
#endif
  for (int i = 0; i < 40 && WiFi.status() != WL_CONNECTED; i++) {
    delay(250);
  }
  if (WiFi.status() == WL_CONNECTED) {
    Serial.printf("# wifi %s %s\n", WiFi.SSID().c_str(), WiFi.localIP().toString().c_str());
  } else {
    logLine("# wifi connect timeout");
  }
}

void setupMqtt() {
  static char willPayload[160];
  snprintf(
      willPayload, sizeof(willPayload),
      "{\"v\":1,\"device_id\":\"%s\",\"online\":false,\"reason\":\"lwt\"}", deviceId());
  static char willTopic[128];
  snprintf(
      willTopic, sizeof(willTopic), "smartbottle/v1/devices/%s/status", deviceId());

  esp_mqtt_client_config_t cfg = {};
  cfg.broker.address.uri = MQTT_URI;
  cfg.credentials.client_id = deviceId();
  cfg.credentials.username = MQTT_USER;
  cfg.credentials.authentication.password = MQTT_PASSWORD;
  cfg.session.last_will.topic = willTopic;
  cfg.session.last_will.msg = willPayload;
  cfg.session.last_will.msg_len = (int)strlen(willPayload);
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
  esp_mqtt_client_register_event(
      mqttClient, MQTT_EVENT_ANY, mqttEventHandler, nullptr);
  esp_mqtt_client_start(mqttClient);
}

void connectWifiAndMqtt() {
  connectWifi();
  if (mqttClient == nullptr) {
    setupMqtt();
  }
}
#endif

void emit(const char *suffix, const char *json) {
  Serial.print("SBJSON:");
  Serial.println(json);
  Serial0.print("SBJSON:");
  Serial0.println(json);
#if USE_WIFI_MQTT
  // Match the serial-bridge mapping: raw sensor frames stay under lab/.
  const char *topicSuffix = strcmp(suffix, "telemetry") == 0 ? "lab/telemetry" : suffix;
  bool retain = strcmp(suffix, "status") == 0;
  publishMqtt(topicSuffix, json, retain);
#endif
}

void setupDisplay() {
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  displayReady = display.begin(SSD1306_SWITCHCAPVCC, OLED_ADDR);
  if (!displayReady) {
    Serial.println("# SSD1306 not found, continuing without display");
    return;
  }
  display.clearDisplay();
  display.setTextSize(1);
  display.setTextColor(SSD1306_WHITE);
  display.setCursor(0, 0);
  display.println("Smart Bottle Lab");
  display.println("desk-dock-s3");
  display.display();
}

void setupScale() {
  scale.begin(PIN_HX_DT, PIN_HX_SCK);
  // Wokwi 5kg HX711 raw range is 0..2100; 0.42 counts/g -> 5 kg full scale.
  // Replace with a measured factor on real hardware; tare on real hardware
  // only after the scale is stable (tare() blocks if HX711 is not ready).
  scale.set_scale(0.42f);
  scale.set_offset(0);
}

void setupSensors() {
  sensors.begin();
  sensors.setResolution(12);
  pinMode(PIN_TRIG, OUTPUT);
  pinMode(PIN_ECHO, INPUT);
  pinMode(PIN_BUZZER, OUTPUT);
  pinMode(PIN_BUTTON, INPUT_PULLUP);
  pinMode(PIN_LED, OUTPUT);
  digitalWrite(PIN_LED, LOW);
#if USE_ADS1115
  ads.begin();
  ads.setGain(GAIN_ONE);
#endif
}

float readSensorVolts(uint8_t adsChannel) {
#if USE_ADS1115
  int16_t raw = ads.readADC_SingleEnded(adsChannel);
  return ads.computeVolts(raw) * 2.0f;  // undo 10k/10k divider
#else
  int pin = adsChannel == 1 ? PIN_TDS_ADC : PIN_TURBIDITY_ADC;
  int raw = analogRead(pin);
  return (raw * 3.3f / 4095.0f) * 2.0f;  // undo 10k/10k divider
#endif
}

int readTdsPpm(float tempC) {
  float v = readSensorVolts(1);
  if (!isfinite(v) || v < 0.0f) {
    return 0;
  }
  // DFRobot SEN0244: EC (uS/cm) from sensor output voltage.
  float ec = (133.42f * v * v * v - 255.86f * v * v + 857.39f * v) * 0.5f;
  float temp = isfinite(tempC) ? tempC : 25.0f;
  float ec25 = ec / (1.0f + 0.02f * (temp - 25.0f));
  int tds = (int)lroundf(ec25 * 0.55f);
  return constrain(tds, 0, 5000);
}

float readTurbidityNtu() {
  float v = readSensorVolts(2);
  if (!isfinite(v) || v <= 0.0f) {
    return 0.0f;
  }
  // SEN0189 typical calibration curve (V is sensor output, 0..4.5 V).
  float ntu = -1120.4f * v * v + 5742.3f * v - 4352.9f;
  return constrain(ntu, 0.0f, 3000.0f);
}

float readDistanceCm() {
  digitalWrite(PIN_TRIG, LOW);
  delayMicroseconds(2);
  digitalWrite(PIN_TRIG, HIGH);
  delayMicroseconds(10);
  digitalWrite(PIN_TRIG, LOW);
  unsigned long duration = pulseIn(PIN_ECHO, HIGH, 30000UL);
  if (duration == 0) {
    return 0.0f;
  }
  return duration / 58.0f;
}

void updateDisplay() {
  if (!displayReady) {
    return;
  }
  display.clearDisplay();
  display.setCursor(0, 0);
  display.print("W: ");
  display.print(lastWeightG, 0);
  display.println(" g");
  display.print("TDS: ");
  display.print(lastTdsPpm);
  display.println(" ppm");
  display.print("NTU: ");
  display.println(lastTurbidityNtu, 1);
  display.print("T: ");
  display.print(lastTempC, 1);
  display.println(" C");
  display.print("Lvl: ");
  display.print(lastDistanceCm, 1);
  display.println(" cm");
  display.display();
}

void sendHello() {
  char buf[256];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"hello\",\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"chip\":\"%s\",\"mac\":\"aa:bb:cc:dd:ee:01\",\"name\":\"%s\"}",
      MODEL, FW_VERSION, CHIP, DEVICE_NAME);
  emit("hello", buf);
}

void sendStatus(bool online) {
#if USE_WIFI_MQTT
  char buf[320];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"status\",\"online\":%s,\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"rssi_dbm\":%d,\"ip\":\"%s\",\"ssid\":\"%s\",\"uptime_s\":%lu,"
      "\"free_heap_bytes\":%u,\"reason\":\"%s\"}",
      online ? "true" : "false", MODEL, FW_VERSION, wifiRssi(), wifiIp(), wifiSsid(),
      millis() / 1000UL, (unsigned)ESP.getFreeHeap(), online ? "" : "shutdown");
#else
  char buf[320];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"status\",\"online\":%s,\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"rssi_dbm\":-52,\"ip\":\"127.0.0.1\",\"ssid\":\"Wokwi-GUEST\",\"reason\":\"%s\"}",
      online ? "true" : "false", MODEL, FW_VERSION, online ? "" : "shutdown");
#endif
  emit("status", buf);
}

void sendHeartbeat() {
#if USE_WIFI_MQTT
  char net[160];
  snprintf(
      net, sizeof(net),
      "\"rssi_dbm\":%d,\"ip\":\"%s\",\"ssid\":\"%s\",\"uptime_s\":%lu,"
      "\"free_heap_bytes\":%u",
      wifiRssi(), wifiIp(), wifiSsid(), millis() / 1000UL, (unsigned)ESP.getFreeHeap());
#else
  char net[64];
  snprintf(net, sizeof(net), "\"rssi_dbm\":-52");
#endif
  char buf[448];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"heartbeat\",\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"weight_g\":%d,\"calibration_error_g\":1.2,\"water_temp_c\":%.1f,"
      "\"tds_ppm\":%d,\"turbidity_ntu\":%.1f,\"distance_cm\":%.1f,%s}",
      MODEL, FW_VERSION, (int)lroundf(lastWeightG),
      isfinite(lastTempC) ? lastTempC : 0.0f, lastTdsPpm,
      lastTurbidityNtu, lastDistanceCm, net);
  emit("heartbeat", buf);
}

void sendTelemetry() {
  char buf[320];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"telemetry\",\"readings\":{\"weight_g\":%d,"
      "\"calibration_error_g\":1.2,\"water_temp_c\":%.1f,\"tds_ppm\":%d,"
      "\"turbidity_ntu\":%.1f,\"distance_cm\":%.1f}}",
      (int)lroundf(lastWeightG), isfinite(lastTempC) ? lastTempC : 0.0f,
      lastTdsPpm, lastTurbidityNtu,
      lastDistanceCm);
  emit("telemetry", buf);
}

void sendDrink(const char *kind, int amountMl, int awayMinutes) {
  char buf[256];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"drink\",\"event_id\":\"wokwi-%08lx-%lu-%lu\",\"kind\":\"%s\","
      "\"amount_ml\":%d,\"away_minutes\":%d}",
      (unsigned long)bootNonce, millis(), drinkSeq++, kind, amountMl, awayMinutes);
  emit("drink", buf);
}

// Simplified local drink detection for the Wokwi demo: a stable weight drop of
// at least 15 g counts as a drink, a stable rise counts as a refill.
void detectDrinkFromWeight() {
  if (fabsf(lastWeightG - stableWeightG) > 3.0f) {
    stableWeightG = lastWeightG;
    lastWeightChangeMs = millis();
    return;
  }
  if (millis() - lastWeightChangeMs < 1000UL) {
    return;
  }
  if (!baselineReady) {
    baselineWeightG = lastWeightG;
    baselineReady = true;
    return;
  }
  float delta = lastWeightG - baselineWeightG;
  if (delta <= -15.0f) {
    sendDrink("drank", (int)lroundf(-delta), 0);
    baselineWeightG = lastWeightG;
  } else if (delta >= 20.0f) {
    sendDrink("refill", (int)lroundf(delta), 0);
    baselineWeightG = lastWeightG;
  }
}

void readAll() {
  if (scale.is_ready()) {
    float value = scale.get_units(3);
    if (isfinite(value)) {
      lastWeightG = value < 0.0f ? 0.0f : value;
    }
  }
  sensors.requestTemperatures();
  float temp = sensors.getTempCByIndex(0);
  if (temp > -50.0f && temp < 125.0f) {
    lastTempC = temp;
  }
  lastTdsPpm = readTdsPpm(lastTempC);
  lastTurbidityNtu = readTurbidityNtu();
  lastDistanceCm = readDistanceCm();
}

void handleButton() {
  static bool lastPressed = false;
  bool pressed = digitalRead(PIN_BUTTON) == LOW;
  if (pressed && !lastPressed) {
    ledOn = !ledOn;
    digitalWrite(PIN_LED, ledOn ? HIGH : LOW);
    tone(PIN_BUZZER, 1800, 120);
  }
  lastPressed = pressed;
}

void setup() {
  bootNonce = esp_random();
  Serial.begin(115200);
  Serial0.begin(115200);
  delay(200);
  logLine("# boot");
  setupDisplay();
  logLine("# display");
  setupScale();
  logLine("# scale");
  setupSensors();
  logLine("# sensors");
#if USE_WIFI_MQTT
  connectWifiAndMqtt();
  // esp-mqtt connects on its own task; wait briefly so hello/status are not
  // dropped on the first boot.
  for (int i = 0; i < 60 && !mqttConnected; i++) {
    delay(250);
  }
#endif
  sendHello();
  logLine("# hello");
  sendStatus(true);
  readAll();
  sendHeartbeat();
  logLine("# heartbeat");
  lastHeartbeatMs = millis();
  lastTelemetryMs = millis();
}

void loop() {
#if USE_WIFI_MQTT
  if (WiFi.status() != WL_CONNECTED || mqttClient == nullptr) {
    connectWifiAndMqtt();
  }
  if (mqttJustConnected) {
    mqttJustConnected = false;
    sendHello();
    sendStatus(true);
  }
#endif
  handleButton();
  readAll();
  detectDrinkFromWeight();
  updateDisplay();

  unsigned long now = millis();
  if (now - lastTelemetryMs >= 1000UL) {
    sendTelemetry();
    lastTelemetryMs = now;
  }
  if (now - lastHeartbeatMs >= HEARTBEAT_INTERVAL_MS) {
    sendHeartbeat();
    lastHeartbeatMs = now;
  }
  delay(50);
}
