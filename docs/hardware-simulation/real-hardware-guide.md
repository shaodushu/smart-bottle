# 真实硬件连接与 bring-up（两块 ESP32-S3）

真实设备不使用自研虚拟聚合；Wokwi 网页只是可视化/固件仿真，真实两块 S3 板分开接线、分开设备 ID、分开验收。
> 单一事实源：`hardware-connection-manifest.yaml`。引脚以原理图/网表/线束图为准，SVG 未给出的针号标 `TBD`，禁止猜。

## 1. 两块 S3 板

| 板 | 设备 ID | model（暂用） | 关键外设 | 固件 |
| --- | --- | --- | --- | --- |
| 桌面基座 S3 | `real-dock-01` | `desk-dock-s3` | HX711 + 应变片、SSD1306、OV2640 FPC、INMP441 + MAX98357A、按键/LED/蜂鸣器 | 现有 `firmware/desk-dock-s3/sketch.ino`；`USE_EMU_INPUTS=0` |
| 瓶底检测 S3 | `real-base-01` | `desk-dock-s3`（复用枚举；靠 ID/name 区分） | ADS1115（TDS AIN1、浊度 AIN2）、DS18B20 | 新增 `firmware/bottle-base-s3`；`USE_ADS1115=1`、`USE_EMU_INPUTS=0` |

- 不新增 `bottle-base-s3` model：现有 SQLite check constraint 和 Flutter 映射没有迁移工具；用 `desk-dock-s3` 兼容。若必须独立 model，另立迁移任务。
- 现有 `firmware/bottle-base-c3` 标 legacy，不再作为真实 S3 路径。
- 一个 device_id 只能一个 MQTT client；真实板不要和 Wokwi/sb-sim 设备共用 ID。

## 2. 接线图

- 真实基座：[`real-dock-s3-wiring.svg`](real-dock-s3-wiring.svg) / [HTML](real-dock-s3-wiring.html)
- 真实瓶底：[`real-base-s3-wiring.svg`](real-base-s3-wiring.svg) / [HTML](real-base-s3-wiring.html)

**虚拟接线 ≠ 真实接线**：

| 信号 | 虚拟 | 真实 |
| --- | --- | --- |
| TDS/浊度 | dock board GPIO1/2 电位器 | 瓶底 S3 + ADS1115 I2C 0x48（AIN1/AIN2） |
| HX711/DS18B20/HC-SR04 | 固件模拟 | dock S3 实际 GPIO7/8、6、9/10 |
| OLED | SSD1306 part 4/5 | dock S3 I2C 4/5（J4） |
| 相机/音频 | camera/audio 独立 board | dock S3 FPC J5 / I2S J3+LS1；针号 TBD |
| 设备拓扑 | Wokwi 单板网页仿真 | 两个设备 `real-dock-01` / `real-base-01` |

## 3. 上电前检查

1. 断电检查 5V/3V3/GND，确认无短路；所有模块共地。
2. 3V3 只给 OLED、ADS1115、DS18B20、HX711 逻辑、上拉；5V 给 HX711 VCC、超声、功放、蜂鸣器、TDS/浊度探头（按模块规格）。
3. 超声 Echo 必须 1k/2k 分压到 3.3V；HX711 应变片四线等长/屏蔽，模拟线远离无线充/DC-DC。
4. OV2640 FPC 方向/滑盖检测脚、音频 I2S 针号，先按 `docs/obsidian/附件/图纸_接线线束图.svg` 和产品原理图确认；未确认的保持 TBD。

## 4. 单项上电顺序

1. 只接 USB-C/5V，测 3V3；I2C 扫描：OLED `0x3C`、ADS1115 `0x48`。
2. 接 DS18B20：读室温；手捏应上升。失败查 4.7k 上拉/GPIO6。
3. 接 HX711：去皮，放 100g/500g 砝码；记录 `set_scale` 与回零。HX711 不 ready 时不要阻塞式 `tare()`。
4. 接超声：不同距离读数稳定；确认 Echo 分压。
5. 接 TDS/浊度到 ADS1115 AIN1/AIN2：先用已知电压/标准液记录 raw/mV；再按 `docs/obsidian/面包板验证方案.md` 标定。TDS 温度补偿使用 DS18B20。
6. 接按键/LED/蜂鸣器：确认极性、限流、NPN 驱动。
7. 相机/音频：只按接线图验证供电/连接；当前固件未完成产品级取流/语音，不把 part demo 当业务闭环。

## 5. 编译/烧录

### Dock S3

```bash
# Arduino/PlatformIO 使用 tools/hardware_lab/firmware/desk-dock-s3/sketch.ino
# 真板编译必须：
#   USE_EMU_INPUTS=0
#   USE_ADS1115 按实际水质前端（dock 默认 0；水质在瓶底）
#   USE_WIFI_MQTT=0 走串口桥，或 1 走直连 MQTT
```

### Base S3

- 新增 `tools/hardware_lab/firmware/bottle-base-s3/sketch.ino`：
  - `MODEL "desk-dock-s3"`（后端兼容）、`DEVICE_ID "real-base-01"`、`CHIP "esp32s3"`
  - I2C SDA4/SCL5、ADS1115 0x48、DS18B20 GPIO6
  - `USE_ADS1115=1`、`USE_EMU_INPUTS=0`
  - 串口 SBJSON 或 `USE_WIFI_MQTT=1`
- 编译前确认 ADS1115/OneWire/DallasTemperature 库；真实 TDS/浊度公式与固件一致。

### 数据上线

```bash
# 串口桥（推荐先跑通）
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id real-dock-01 --model desk-dock-s3 \
  --source serial:/dev/cu.usbmodem... --hold

./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id real-base-01 --model desk-dock-s3 \
  --source serial:/dev/cu.usbmodem... --hold
```

- 直连 MQTT 时确认固件已订阅 `command`/`reminder/command`/`ota/command`，否则 App 命令/提醒/OTA 会等待。
- App 绑定 `real-dock-01`/`real-base-01`；后台核对 heartbeat 水质/重量/在线状态。

## 6. 验收清单

- [ ] 断电无短路；5V/3V3/GND 正确；共地。
- [ ] I2C：OLED 0x3C、ADS1115 0x48。
- [ ] DS18B20 室温/手捏变化。
- [ ] HX711 去皮/100g/500g 线性、回零。
- [ ] 超声不同距离稳定。
- [ ] TDS/浊度 raw/mV 与标准液标定记录。
- [ ] 按键/LED/蜂鸣器。
- [ ] dock/base 分别上线；App 绑定；后台心跳/水质/重量。
- [ ] 相机 FPC/音频 I2S 接线与供电（产品级固件链路另验）。
- [ ] 所有 TBD 项已在原理图/网表确认并回填 manifest。

## 7. 当前缺口

- 相机/音频产品级固件链路未完成；只支持接线/part 验证，不支持“真实相机坐姿/真实语音提醒”闭环。
- BLE/无线充/电池管理未实现或不在此仓库；真实产品若需要，另立硬件/固件任务。
- C3 瓶底为 legacy；真实 S3 瓶底固件/ADS1115 标定需上板验证。
- 真实 OTA flash 写入/回滚未实现；OTA 状态机仍用 `sb-sim` 验证。
