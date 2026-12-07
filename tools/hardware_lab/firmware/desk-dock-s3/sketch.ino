// Smart Bottle Hardware Lab — ESP32-S3 desktop dock
// Wokwi: board-esp32-s3-devkitc-1 + HX711 + SSD1306 + DS18B20 + pots + HC-SR04
// Real breadboard: same sketch, set USE_ADS1115=1 and wire ADS1115 AIN1/AIN2.
//
// Serial protocol (one JSON per line, prefixed with SBJSON:):
//   hello / status / heartbeat / telemetry
// The bridge (`sb-sim bridge`) maps these to MQTT. Direct Wi-Fi MQTT is optional.

#include <Arduino.h>
#include <esp_system.h>
#include <math.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <HX711.h>
#include <OneWire.h>
#include <DallasTemperature.h>

#ifndef USE_ADS1115
#define USE_ADS1115 0  // Wokwi: 0 (pots on ESP32 ADC); breadboard: 1 (ADS1115 AIN1/AIN2)
#endif

#ifndef USE_WIFI_MQTT
#define USE_WIFI_MQTT 0  // direct Wi-Fi MQTT is optional; default is serial bridge
#endif

#if USE_ADS1115
#include <Adafruit_ADS1X15.h>
Adafruit_ADS1115 ads;
#endif

#if USE_WIFI_MQTT
#include <WiFi.h>
#include <PubSubClient.h>
#include "secrets.h"
WiFiClient netClient;
PubSubClient mqtt(netClient);
#endif

#define MODEL "desk-dock-s3"
#define CHIP "esp32s3"
#define FW_VERSION "0.1.0"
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

void emit(const char *suffix, const char *json) {
  Serial.print("SBJSON:");
  Serial.println(json);
  Serial0.print("SBJSON:");
  Serial0.println(json);
#if USE_WIFI_MQTT
  if (!mqtt.connected()) {
    return;
  }
  String topic = String("smartbottle/v1/devices/") + deviceId() + "/" + suffix;
  mqtt.publish(topic.c_str(), json);
#endif
}

#if USE_WIFI_MQTT
void connectWifiAndMqtt() {
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  for (int i = 0; i < 30 && WiFi.status() != WL_CONNECTED; i++) {
    delay(500);
  }
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  if (mqtt.connect(deviceId(), MQTT_USER, MQTT_PASSWORD)) {
    logLine("# direct MQTT connected");
  }
}
#endif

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
  char buf[192];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"status\",\"online\":%s,\"rssi_dbm\":-52,"
      "\"ip\":\"127.0.0.1\",\"ssid\":\"Wokwi-GUEST\",\"reason\":\"%s\"}",
      online ? "true" : "false", online ? "" : "shutdown");
  emit("status", buf);
}

void sendHeartbeat() {
  char buf[320];
  snprintf(
      buf,
      sizeof(buf),
      "{\"type\":\"heartbeat\",\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"weight_g\":%d,\"calibration_error_g\":1.2,\"water_temp_c\":%.1f,"
      "\"tds_ppm\":%d,\"turbidity_ntu\":%.1f,\"distance_cm\":%.1f,"
      "\"rssi_dbm\":-52}",
      MODEL, FW_VERSION, (int)lroundf(lastWeightG),
      isfinite(lastTempC) ? lastTempC : 0.0f, lastTdsPpm,
      lastTurbidityNtu, lastDistanceCm);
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
  if (!mqtt.connected()) {
    connectWifiAndMqtt();
  }
  mqtt.loop();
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
