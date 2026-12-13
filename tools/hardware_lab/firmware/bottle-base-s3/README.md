# bottle-base-s3 · 真实瓶底检测 S3 固件

真实硬件路径：ESP32-S3 + ADS1115（TDS AIN1、浊度 AIN2）+ DS18B20。
现有 `bottle-base-c3` 标 legacy，不再作为真实路径；Wokwi 网页项目也不是这块真实板的替代。

## 接线

| 信号 | ESP32-S3 | 说明 |
| --- | --- | --- |
| I2C SDA | GPIO4 | ADS1115 0x48；4.7k 上拉 3V3 |
| I2C SCL | GPIO5 | 4.7k 上拉 3V3 |
| TDS OUT | ADS1115 AIN1 | 0–2.3V 直连（无需分压）；0.1µF 可选 |
| 浊度 OUT | ADS1115 AIN2 | 10k/10k 分压 → AIN2（0–5V 输出） |
| DS18B20 DQ | GPIO6 | 4.7k 上拉 3V3 |
| 供电 | 5V/3V3/GND | 探头 5V；逻辑 3V3；所有模块共地 |

> 已购 TDS 模块 AO 为 0–2.3V，直连 AIN1；固件 `TDS_DIVIDER=1.0`。浊度按 0–5V 输出保留 10k/10k 分压，`TURB_DIVIDER=2.0`。只有换 0–5V TDS 探头时才把 `TDS_DIVIDER` 改为 2.0。

详细图：`docs/hardware-simulation/real-base-s3-wiring.svg`；单一事实源：`docs/hardware-simulation/hardware-connection-manifest.yaml`。

## 编译

Arduino-ESP32：

- Board: **ESP32-S3 DevKitC-1**（或实际 S3 板）
- Libraries: `Adafruit ADS1X15`、`OneWire`、`DallasTemperature`
- `sketch.ino` 复制为同名 `bottle-base-s3/bottle-base-s3.ino` 再用 Arduino IDE/CLI 编译（Arduino 要求文件夹同名）。

PlatformIO（可选）：

```bash
PIO_BIN=/path/to/pio ./build.sh   # 复制 sketch.ino -> src/main.cpp 并编译
```

`platformio.ini` 已固定 espressif32 9.0.0、ADS1X15 2.6.2、OneWire 2.3.8、DallasTemperature 4.0.6。

## 运行

- 串口 115200，输出 `SBJSON:` 行。
- 推荐先串口桥：
  ```bash
  ./tools/hardware_lab/scripts/lab.sh bridge \
    --device-id real-base-01 --model desk-dock-s3 \
    --source serial:/dev/cu.usbmodem... --hold
  ```
- 设备 ID `real-base-01`；后端 model 暂用 `desk-dock-s3`（复用现有枚举）。
- App 绑定 `real-base-01`；管理端核对水质/温度。

## 标定

- TDS/浊度按 `docs/obsidian/面包板验证方案.md`；先记录 ADS1115 raw/mV，再用标准液/已知电压换算。
- DS18B20 参与 TDS 温度补偿；未接 DS18B20 时公式按 25°C。
- 不要用 ESP32 ADC 电位器替代 ADS1115：真板必须 `0x48` I2C。

## 当前缺口

- 相机/音频不在这块板；它们属于桌面基座。
- BLE/无线充/电池管理未实现；如真实产品需要，另立硬件/固件任务。
- 真实 OTA flash 未实现；OTA 状态机仍用 `sb-sim` 验证。
