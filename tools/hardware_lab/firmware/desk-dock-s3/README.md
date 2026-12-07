# desk-dock-s3 · Wokwi / 面包板固件

桌面基座实验室固件：ESP32-S3 + HX711 称重 + SSD1306 OLED + DS18B20 + TDS/浊度电位器 + HC-SR04 + 蜂鸣器/按键/LED。

## Wokwi 使用

1. 打开在线项目 <https://wokwi.com/projects/482635302091211777>，或打开 <https://wokwi.com/> 新建 **ESP32-S3 DevKitC-1** 项目。
2. 把本目录的 `diagram.json`、`sketch.ino` 粘贴/导入到项目。
3. 在 Library Manager 添加：`Adafruit GFX Library`、`Adafruit SSD1306`、`HX711`、`OneWire`、`DallasTemperature`（或直接使用 `libraries.txt`）。
4. 运行；串口监视器 115200 应出现 `SBJSON:{"type":"hello"...}`，之后 1 Hz telemetry、30 s heartbeat。
5. 拖动 DS18B20 温度、两个电位器、HC-SR04 距离，确认串口数值变化；HX711 载荷用 Wokwi Automation 场景设置 `load`（或在代码里先写死一个重量）观察 `weight_g`。

> Wokwi 没有 ADS1115 官方件，所以默认 `USE_ADS1115=0`，TDS/浊度用 ESP32 ADC + 电位器模拟“分压后的传感器输出”。真板按 `docs/obsidian/面包板验证方案.md` 接 ADS1115，并把 `USE_ADS1115` 改为 1。

## 串口 → MQTT

把 Wokwi 网页串口输出复制/保存为文件（不用 Wokwi CLI/CI），然后：

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:/path/to/wokwi-serial.log --hold
```

也可直接：

```bash
cd tools/device_sim
uv run sb-sim bridge --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:samples/desk-dock-serial.jsonl --hold
```

## 真板烧录

- Arduino IDE/CLI 要求 `.ino` 与文件夹同名；真板编译前把 `sketch.ino` 复制/重命名为 `desk-dock-s3.ino`（或新建同名工程再粘贴）。
- 按 `docs/hardware-simulation/wiring.md` 接线；`USE_ADS1115=1`、`USE_WIFI_MQTT` 按需。
- 直连 MQTT：把 `secrets.h.example` 复制为 `secrets.h` 填 Wi-Fi / broker / device 账号；broker 用 Mac 的局域网 IP，端口 1883。`secrets.h` 已 gitignore。
- 串口模式：`USE_WIFI_MQTT=0`，USB 接 Mac，`sb-sim bridge --source serial:/dev/cu.usbmodem...`。
- 称重标定：`scale.set_scale(0.42f)` 只是 Wokwi 5 kg 的近似值；真板用 100 g / 500 g 砝码重算并替换。
- 直连模式不实现 OTA；OTA 链路请用 `sb-sim run` 验证，避免后台任务挂 30 分钟。

## 本地编译（可选，当前未安装 arduino-cli）

```bash
# macOS 有 Homebrew 时：
brew install arduino-cli
arduino-cli core update-index
arduino-cli core install esp32:esp32
arduino-cli lib install "Adafruit GFX Library" "Adafruit SSD1306" "Adafruit BusIO" \
  "HX711" "OneWire" "DallasTemperature"

# Arduino 要求 .ino 与文件夹同名，先复制到临时目录：
mkdir -p build/arduino/desk-dock-s3
cp sketch.ino build/arduino/desk-dock-s3/desk-dock-s3.ino
arduino-cli compile --fqbn esp32:esp32:esp32s3 \
  --output-dir build/arduino/desk-dock-s3 build/arduino/desk-dock-s3
```

没有 Homebrew 时从 <https://github.com/arduino/arduino-cli/releases> 下载 macOS arm64 包。首次安装 ESP32 core 体积较大（数百 MB），按网络情况决定是否本地编译；Wokwi 在线编译不需要它。

## 引脚

| 信号 | 引脚 |
| --- | --- |
| I2C SDA / SCL | GPIO4 / GPIO5 |
| DS18B20 DQ | GPIO6（4.7k 上拉到 3V3） |
| HX711 DT / SCK | GPIO7 / GPIO8 |
| 超声 Trig / Echo | GPIO9 / GPIO10（Echo 1k/2k 分压） |
| 蜂鸣器 | GPIO12 |
| 按键 | GPIO13（内部上拉，另一端 GND） |
| LED | GPIO14（330Ω） |
| TDS / 浊度（Wokwi ADC 替代） | GPIO1 / GPIO2（真板走 ADS1115 AIN1/AIN2） |
