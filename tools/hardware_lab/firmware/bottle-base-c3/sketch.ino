// Smart Bottle Hardware Lab — ESP32-C3 bottle detection base
// Wokwi: board-esp32-c3-devkitm-1 + DS18B20 + TDS/turbidity potentiometers.
//
// This lab stand-in bypasses the real BLE -> desk-dock link: it prints
// SBJSON lines and `sb-sim bridge` publishes them directly to MQTT, so the
// backend can show a bottle-base-c3 device. BLE is deliberately not simulated.

#include <Arduino.h>
#include <math.h>
#include <OneWire.h>
#include <DallasTemperature.h>

#define MODEL "bottle-base-c3"
#define CHIP "esp32c3"
#define FW_VERSION "0.1.0"
#define DEVICE_ID "wokwi-base-01"
#define DEVICE_NAME "Wokwi Bottle Base"

#define PIN_DS18B20 2
#define PIN_TDS_ADC 0
#define PIN_TURBIDITY_ADC 1

OneWire oneWire(PIN_DS18B20);
DallasTemperature sensors(&oneWire);

unsigned long lastHeartbeatMs = 0;
unsigned long lastTelemetryMs = 0;
float lastTempC = NAN;
int lastTdsPpm = 0;
float lastTurbidityNtu = 0.0f;
const int batteryPct = 86;

void logLine(const char *text) {
  Serial.println(text);
  Serial0.println(text);
}

void emit(const char *suffix, const char *json) {
  Serial.print("SBJSON:");
  Serial.println(json);
  Serial0.print("SBJSON:");
  Serial0.println(json);
  (void)suffix;  // serial-only; the bridge derives the topic from "type"
}

float readSensorVolts(int pin) {
  int raw = analogRead(pin);
  return (raw * 3.3f / 4095.0f) * 2.0f;  // undo 10k/10k divider
}

int readTdsPpm(float tempC) {
  float v = readSensorVolts(PIN_TDS_ADC);
  float ec = (133.42f * v * v * v - 255.86f * v * v + 857.39f * v) * 0.5f;
  float temp = isfinite(tempC) ? tempC : 25.0f;
  float ec25 = ec / (1.0f + 0.02f * (temp - 25.0f));
  return constrain((int)lroundf(ec25 * 0.55f), 0, 5000);
}

float readTurbidityNtu() {
  float v = readSensorVolts(PIN_TURBIDITY_ADC);
  float ntu = -1120.4f * v * v + 5742.3f * v - 4352.9f;
  return constrain(ntu, 0.0f, 3000.0f);
}

void sendHello() {
  char buf[192];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"hello\",\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"chip\":\"%s\",\"mac\":\"aa:bb:cc:dd:ee:02\",\"name\":\"%s\"}",
      MODEL, FW_VERSION, CHIP, DEVICE_NAME);
  emit("hello", buf);
}

void sendStatus(bool online) {
  char buf[160];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"status\",\"online\":%s,\"rssi_dbm\":-55,"
      "\"ip\":\"127.0.0.1\",\"ssid\":\"Wokwi-GUEST\"}",
      online ? "true" : "false");
  emit("status", buf);
}

void sendHeartbeat() {
  char buf[220];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"heartbeat\",\"model\":\"%s\",\"fw_version\":\"%s\","
      "\"water_temp_c\":%.1f,\"tds_ppm\":%d,\"turbidity_ntu\":%.1f,"
      "\"battery_pct\":%d,\"rssi_dbm\":-55}",
      MODEL, FW_VERSION, isfinite(lastTempC) ? lastTempC : 0.0f,
      lastTdsPpm, lastTurbidityNtu, batteryPct);
  emit("heartbeat", buf);
}

void sendTelemetry() {
  char buf[220];
  snprintf(
      buf, sizeof(buf),
      "{\"type\":\"telemetry\",\"readings\":{\"water_temp_c\":%.1f,"
      "\"tds_ppm\":%d,\"turbidity_ntu\":%.1f,\"battery_pct\":%d}}",
      isfinite(lastTempC) ? lastTempC : 0.0f, lastTdsPpm,
      lastTurbidityNtu, batteryPct);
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
  logLine("# boot");
  sensors.begin();
  sensors.setResolution(12);
  logLine("# sensors");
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
  readAll();
  unsigned long now = millis();
  if (now - lastTelemetryMs >= 1000UL) {
    sendTelemetry();
    lastTelemetryMs = now;
  }
  if (now - lastHeartbeatMs >= 30000UL) {
    sendHeartbeat();
    lastHeartbeatMs = now;
  }
  delay(100);
}
