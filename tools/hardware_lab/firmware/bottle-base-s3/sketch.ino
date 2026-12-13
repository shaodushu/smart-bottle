// Smart Bottle Hardware Lab — ESP32-S3 bottle-base / water detection board
// Real hardware path: ADS1115 (TDS AIN1, turbidity AIN2) + DS18B20.
// Serial SBJSON output is consumed by `sb-sim bridge`; no C3, no BLE here.
//
// Build: Arduino-ESP32 target esp32s3, libraries Adafruit ADS1X15, OneWire,
// DallasTemperature. Optional `USE_WIFI_MQTT` is intentionally not implemented
// in this lab sketch; use the serial bridge first.

#include <Arduino.h>
#include <Wire.h>
#include <Adafruit_ADS1X15.h>
#include <OneWire.h>
#include <DallasTemperature.h>

#define MODEL "desk-dock-s3"  // backend enum compatibility; physical role is bottle base
#define CHIP "esp32s3"
#define FW_VERSION "0.2.0"
#define DEVICE_ID "real-base-01"
#define DEVICE_NAME "ESP32-S3 Water Base"

#define PIN_I2C_SDA 4
#define PIN_I2C_SCL 5
#define PIN_DS18B20 6
#define ADS_ADDR 0x48
#define ADS_TDS_CHANNEL 1    // AIN1
#define ADS_TURB_CHANNEL 2   // AIN2
#define TDS_DIVIDER 1.0f     // TDS Board V1.0 AOUT 0-2.3V, straight to AIN1
#define TURB_DIVIDER 2.0f    // turbidity 0-5V output via 10k/10k divider

#ifndef HEARTBEAT_INTERVAL_MS
#define HEARTBEAT_INTERVAL_MS 30000UL
#endif

Adafruit_ADS1115 ads;
OneWire oneWire(PIN_DS18B20);
DallasTemperature sensors(&oneWire);

unsigned long lastHeartbeatMs = 0;
unsigned long lastTelemetryMs = 0;
float lastTempC = NAN;
int lastTdsPpm = 0;
float lastTurbidityNtu = 0.0f;

void logLine(const char *text) {
  Serial.println(text);
  Serial0.println(text);
}

void emit(const char *suffix, const char *json) {
  Serial.print("SBJSON:");
  Serial.println(json);
  Serial0.print("SBJSON:");
  Serial0.println(json);
  (void)suffix;
}

float readAdsVolts(int channel) {
  int16_t raw = ads.readADC_SingleEnded(channel);
  return ads.computeVolts(raw);
}

int readTdsPpm(float tempC) {
  float v = readAdsVolts(ADS_TDS_CHANNEL) * TDS_DIVIDER;
  float ec = (133.42f * v * v * v - 255.86f * v * v + 857.39f * v) * 0.5f;
  float temp = isfinite(tempC) ? tempC : 25.0f;
  float ec25 = ec / (1.0f + 0.02f * (temp - 25.0f));
  return constrain((int)lroundf(ec25 * 0.55f), 0, 5000);
}

float readTurbidityNtu() {
  float v = readAdsVolts(ADS_TURB_CHANNEL) * TURB_DIVIDER;
  float ntu = -1120.4f * v * v + 5742.3f * v - 4352.9f;
  return constrain(ntu, 0.0f, 3000.0f);
}

void sendHello() {
  char buf[192];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"hello\",\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"chip\":\"%s\",\"mac\":\"aa:bb:cc:dd:ee:03\",\"name\":\"%s\"}",
      MODEL, FW_VERSION, CHIP, DEVICE_NAME);
  emit("hello", buf);
}

void sendStatus(bool online) {
  char buf[160];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"status\",\"online\":%s,\"rssi_dbm\":-50,"
      "\"ip\":\"serial\",\"ssid\":\"real-s3\"}",
      online ? "true" : "false");
  emit("status", buf);
}

void sendHeartbeat() {
  char buf[240];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"heartbeat\",\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"water_temp_c\":%.1f,\"tds_ppm\":%d,\"turbidity_ntu\":%.1f,"
      "\"rssi_dbm\":-50}",
      MODEL, FW_VERSION, isfinite(lastTempC) ? lastTempC : 0.0f,
      lastTdsPpm, lastTurbidityNtu);
  emit("heartbeat", buf);
}

void sendTelemetry() {
  char buf[240];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"telemetry\",\"readings\":{\"water_temp_c\":%.1f,"
      "\"tds_ppm\":%d,\"turbidity_ntu\":%.1f}}",
      isfinite(lastTempC) ? lastTempC : 0.0f, lastTdsPpm,
      lastTurbidityNtu);
  emit("telemetry", buf);
}

void readAll() {
  sensors.requestTemperatures();
  float temp = sensors.getTempCByIndex(0);
  if (temp > -50.0f && temp < 125.0f) {
    lastTempC = temp;
  }
  lastTdsPpm = readTdsPpm(lastTempC);
  lastTurbidityNtu = readTurbidityNtu();
}

void setup() {
  Serial.begin(115200);
  Serial0.begin(115200);
  delay(200);
  logLine("# boot s3 base");

  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  if (!ads.begin(ADS_ADDR, &Wire)) {
    logLine("# ERROR ADS1115 not found at 0x48");
  } else {
    ads.setGain(GAIN_ONE);
    logLine("# ADS1115 0x48 ready");
  }

  sensors.begin();
  sensors.setResolution(12);
  logLine("# DS18B20 ready");

  sendHello();
  sendStatus(true);
  readAll();
  sendHeartbeat();
  logLine("# heartbeat");
  lastHeartbeatMs = millis();
  lastTelemetryMs = millis();
}

void loop() {
  readAll();
  unsigned long now = millis();
  if (now - lastTelemetryMs >= 1000UL) {
    sendTelemetry();
    lastTelemetryMs = now;
  }
  if (now - lastHeartbeatMs >= HEARTBEAT_INTERVAL_MS) {
    sendHeartbeat();
    lastHeartbeatMs = now;
  }
  delay(100);
}
