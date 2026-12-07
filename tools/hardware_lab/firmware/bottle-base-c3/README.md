> **LEGACY**：真实产品已统一 ESP32-S3；真实瓶底看 `../bottle-base-s3/`。本目录仅保留 C3 历史/Wokwi legacy。

# bottle-base-c3 · Wokwi 检测底座

ESP32-C3 检测底座的实验室替身：DS18B20 水温 + 两个电位器模拟 TDS / 浊度（分压后的 ADC 信号）。

## Wokwi 使用

1. 打开 <https://wokwi.com/>，新建 **ESP32-C3-DevKitM-1** 项目。
2. 导入本目录 `diagram.json` 与 `sketch.ino`，Library Manager 添加 `OneWire`、`DallasTemperature`。
3. 运行；串口 115200 输出 `SBJSON:{"type":"hello"...}`，1 Hz telemetry / 30 s heartbeat。
4. 拖动 DS18B20 温度与电位器，确认 `water_temp_c`、`tds_ppm`、`turbidity_ntu` 变化。

## 串口 → MQTT

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-base-01 --model bottle-base-c3 \
  --source file:/path/to/wokwi-c3-serial.log --hold
```

## 真板烧录

Arduino IDE/CLI 要求 `.ino` 与文件夹同名；真板编译前把 `sketch.ino` 复制/重命名为 `bottle-base-c3.ino`（或新建同名工程再粘贴）。引脚见文末；真板 TDS/浊度走 ADS1115，本 Wokwi 版用 ADC 电位器替代。

## 关键限制

- **不模拟 BLE → 桌面基座**：真实产品的瓶底通过 BLE 把数据交给基座，再由基座 Wi-Fi 上云；仓库目前没有 BLE 桥接固件。实验室用 `sb-sim bridge` 把 C3 串口直接当 MQTT 设备，这是有意的替代。
- **不模拟无线充 / 电池 / IP5306**：`battery_pct` 固定 86，只用于字段演示。
- 真板 TDS / 浊度按 `docs/obsidian/面包板验证方案.md` 走 ADS1115；本 Wokwi 版用 ESP32 ADC + 电位器替代。
- 引脚：DS18B20 GPIO2；TDS ADC GPIO0；浊度 ADC GPIO1。
