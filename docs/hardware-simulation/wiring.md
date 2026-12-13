# 设备线路走线（硬件接线 + 数据链路）

本文把「设备线路走线」拆成两部分：

1. **硬件走线**：两块板之间、板与传感器/外设之间、面包板逐针。
2. **数据链路**：设备 → MQTT → FastAPI → SQLite → 管理后台/App。

> 依据：`docs/obsidian/硬件工程与制造.md`、`docs/obsidian/面包板验证方案.md`、`docs/obsidian/附件/图纸_接线线束图.svg`。连接器逐针网络名 SVG 未给出的，统一标 `TBD`，实施时从 KiCad 原理图/网表确认，禁止猜。
>
> **真实硬件统一使用 ESP32-S3，两块板都是 S3；C3 仅 legacy。** 当前真实接线图：
> [`real-dock-s3-wiring.svg`](real-dock-s3-wiring.svg)、[`real-base-s3-wiring.svg`](real-base-s3-wiring.svg)、
> [`real-hardware-guide.md`](real-hardware-guide.md)、[`hardware-connection-manifest.yaml`](hardware-connection-manifest.yaml)。
> Wokwi 网页项目：[S3 桌面基座](https://wokwi.com/projects/482635302091211777)。Wokwi 接线 ≠ 真实产品接线。
>
> **2026-12-13 单板验证现状**：当前真机 `s3cam-posture-01` 是单块 N16R8-CAM，ADS1115 I2C 用 **GPIO21/38**（ADDR→GND=0x48，TDS AOUT→AIN1），不是本页产品瓶底板的 GPIO4/5；以 `hardware-connection-manifest.yaml` 的 `real_camera_s3` 为准。

## 1. 产品硬件架构

| 板 | 主控 | 供电 | 承担功能 | 与另一块板的关系 |
| --- | --- | --- | --- | --- |
| 检测底座（瓶底） | ESP32-S3（真实当前；C3 仅 legacy） | 电池/无线充按产品原理图 | DS18B20 温度、ADS1115 TDS/EC（AIN1）、浊度（AIN2）；pH/余氯预留 | 真实 lab 先直连 MQTT/串口；BLE 桥接仍无固件 |
| 桌面基座 | ESP32-S3-WROOM-1-N8，Ø70 mm | USB-C 5 V + 无线充 TX | HX711 称重、MAX98357A 语音、SSD1306 OLED、Wi-Fi 网关、OV2640 立板摄像头 | Wi-Fi → 云端/后台；无线充 TX → 瓶底 RX |

```mermaid
flowchart LR
  subgraph BOTTLE["检测底座（ESP32-S3）"]
    TDS["TDS/EC SEN0244"] --> AFE["ADS1115"]
    TUR["浊度 SEN0189"] --> AFE
    TEMP["DS18B20"] --> S3["ESP32-S3"]
    AFE --> S3
    BATT["1500 mAh + IP5306"] --> S3
    RX["无线充 RX"] --> BATT
  end
  subgraph DOCK["桌面基座（ESP32-S3）"]
    HX["HX711 + 应变片"] --> S3["ESP32-S3"]
    OLED["SSD1306 OLED"] --> S3
    CAM["OV2640 立板"] --> S3
    MIC["I2S 麦克风"] --> S3
    S3 --> SPK["MAX98357A + 4Ω 3W"]
    TX["无线充 TX"] --> RX
  end
  S3 -. "BLE/桥接（未实现，可先直连）" .-> S3
  S3 -- "Wi-Fi MQTT" --> CLOUD["Mosquitto → FastAPI → SQLite → 管理后台"]
```

## 2. 板间线束（J1–J5）

### 2.1 检测底座（真实 S3；C3 legacy）

| 位号 | 连接器 | 信号 | 去向 | 备注 |
| --- | --- | --- | --- | --- |
| J2 | 1×06 | 1–4 EC/浊度/预留×2；5 GND；6 +3V3 | 探头组 | 模拟信号远离无线充线圈 |
| J3 | BNC | 1/2 预留 | pH 电极 | 本期不装 |
| J4 | 1×05 | 1–4 UART/SWD | 烧录/调试 | 针号映射 TBD |
| J5 | 1×02 | 1/2 +3V3/LED_DRV | 排液阀/LED | 线色/长度按线束图 |
| BT1 | 焊盘 | VBAT/GND | 1500 mAh 电池 | — |
| RX | 焊盘/线圈 | 无线充输入 | 基座 TX | 同心度、灌封 |

### 2.2 桌面基座 S3

| 位号 | 连接器 | 信号 | 去向 | 备注 |
| --- | --- | --- | --- | --- |
| J1 | USB-C 16P | A4B9 VBUS 5V | 外部供电 | — |
| J2 | 1×04 | 1–4 激励/信号 | 应变片 ×4 | 等长、屏蔽、模拟包地 |
| J3 | 1×04 | 1–4 I2S 麦克风 | 麦克风模块 | 针号映射 TBD |
| J4 | 1×04 | 1–4 I2C/5V/GND | OLED | 地址 0x3C |
| J5 | FPC6 | 1–6 CAM_D0/CLK | OV2640 立板 | 全系标配，带滑盖检测脚 |
| LS1 | 焊盘 | I2S_DOUT | 4Ω 3W 喇叭 | — |
| TX | 焊盘/线圈 | 无线充发射 | 瓶底 RX | 与 RX 同心 |
| SW1 | 1×02 | KEY/GND | 配网/闭嘴键 | 内部上拉 |

### 2.3 线束加工表（W1–W7）

| 编号 | 起点 → 终点 | 芯数 | 线色/规格 | 长度 | 备注 |
| --- | --- | --- | --- | --- | --- |
| W1 | J2 → 探头组 | 6 | ULA 28AWG 彩排 | 80 mm | 模拟信号，远离线圈 |
| W2 | J3 → 预留 BNC（不装） | 2 | 同轴屏蔽线 | 100 mm | 本期不焊接 |
| W3 | J5 → 阀/LED | 2 | UL1007 26AWG | 60 mm | 避光走线 |
| W4 | J2 → 应变片 | 4 | 屏蔽双绞 26AWG | 120 mm | 等长、包地 |
| W5 | J3 → 麦克风 | 4 | ULA 28AWG | 70 mm | 数字信号 |
| W6 | J4 → OLED | 4 | ULA 28AWG | 50 mm | I2C |
| W7 | J5 → 摄像头 | 6 | FPC 排线 | 80 mm | 全系标配 |

布线红线：模拟探头线（W1/W2）与无线充线圈、DC-DC 分开走；应变片四线等长并屏蔽；所有屏蔽层在基座侧单点接地。

> 线束加工表（W1–W7 的线色/长度/芯数）见 `docs/obsidian/附件/图纸_接线线束图.svg` 下半部分；本文只列连接器、信号与去向。J1–J5 的逐针网络名若 SVG 未给出，按 `TBD` 处理。

## 3. 面包板逐针（ESP32-S3 DevKitC-1）

> 这是 `docs/obsidian/面包板验证方案.md` 的可执行摘要；Wokwi 工程引脚与本节一致。

| 信号 | 模块脚 | ESP32-S3 | Wokwi 替代 | 备注 |
| --- | --- | --- | --- | --- |
| I2C SDA | ADS1115/OLED SDA | GPIO4 | GPIO4 | ADS1115 0x48、OLED 0x3C |
| I2C SCL | ADS1115/OLED SCL | GPIO5 | GPIO5 | 4.7 kΩ 上拉到 3V3 |
| TDS OUT | ADS1115 AIN1 | — | GPIO1 电位器 | 0–2.3V 直连（无需分压）；0.1µF 可选 |
| 浊度 OUT | ADS1115 AIN2 | — | GPIO2 电位器 | 10k+10k 分压 + 0.1 µF（0–5V 输出时） |
| DS18B20 DQ | DQ | GPIO6 | GPIO6 | 4.7 kΩ 上拉到 3V3 |
| HX711 DT | DT | GPIO7 | HX711 件 | DT 可串 1 kΩ |
| HX711 SCK | SCK | GPIO8 | HX711 件 | — |
| 超声 Trig | Trig | GPIO9 | HC-SR04 | JSN-SR04T 真板 |
| 超声 Echo | Echo | GPIO10 | HC-SR04 | 1k+2k 分压到 3.3 V |
| 蜂鸣器 | + | GPIO12 | 蜂鸣器 | 1 kΩ → NPN → 5 V |
| 按键 | — | GPIO13 | 按键 | 内部上拉，另一端 GND |
| WS2812B | DIN | GPIO14 | LED | 330 Ω，5 V + 1000 µF |
| 摄像头 | 5V/U0R/U0T/GPIO0/GPIO15 | 独立 5 V | OV2640 part（独立 smoke） | ESP32-CAM MJPEG；主固件未接摄像头 |

供电与共地：

| 源 | 接到 | 说明 |
| --- | --- | --- |
| USB-C 5 V / 2 A | ESP32 USB | 开发板 LDO 出 3V3 |
| 面包板 5 V 轨 | TDS/浊度 VCC、HX711 VCC、超声 VCC、ESP32-CAM 5V、蜂鸣器 + | ESP32-CAM 峰值大，单独 5 V/1 A 支轨 |
| ESP32 3V3 | ADS1115 VDD、OLED VCC、DS18B20 VDD、上拉 | 逻辑侧 |
| GND | 所有模块 GND | 不共地读数会漂 |

> Wokwi 没有 ADS1115 官方 part，所以仿真用 ESP32 ADC + 电位器模拟传感器模拟量；真板必须按上表走 ADS1115，再设 `USE_ADS1115=1`。

### 3.1 真实瓶底 S3 逐针

| 信号 | 模块脚 | ESP32-S3 | 备注 |
| --- | --- | --- | --- |
| I2C SDA | ADS1115 SDA | GPIO4 | 0x48；4.7k 上拉到 3V3 |
| I2C SCL | ADS1115 SCL | GPIO5 | 4.7k 上拉到 3V3 |
| TDS OUT | ADS1115 AIN1 | — | 0–2.3V 直连（无需分压）；0.1µF 可选 |
| 浊度 OUT | ADS1115 AIN2 | — | 10k/10k 分压；0.1µF（0–5V 输出时） |
| DS18B20 DQ | DQ | GPIO6 | 4.7k 上拉到 3V3 |
| 供电 | 5V/3V3/GND | — | 探头 5V；逻辑 3V3；共地 |

真实瓶底图：[`real-base-s3-wiring.svg`](real-base-s3-wiring.svg)；固件：`tools/hardware_lab/firmware/bottle-base-s3/`。

## 4. 数据链路

### 4.1 当前实现（本仓库）

```mermaid
flowchart LR
  DEV["ESP32 / sb-sim"] -- "MQTT 1883 或 ws://host:8080/mqtt<br/>user=device, client_id=device_id" --> MQ["Mosquitto"]
  MQ -- "MQTT 1883<br/>user=backend" --> BE["FastAPI"]
  BE --> DB[("SQLite")]
  BE --> AD["Next.js 管理后台<br/>3–5s 轮询"]
  BE -- "ota/command（不 retain）" --> MQ
  DEV -- "签名 URL HTTP 下载固件" --> BE
```

- Topic 前缀：`smartbottle/v1/devices/{device_id}`；设备 ID 同时是 MQTT `client_id`。
- 设备→后端：`status`（retained）、`heartbeat`、`hello`、`ota/*`、`drink`、`posture`、`water`、`reminder`、`command/result`。
- `heartbeat` 可选携带水温/TDS/浊度/电量/距离/重量/校准误差；后端入库并在设备详情展示。
- 传感器高频原始流可走 `.../lab/telemetry`（后端不订阅、不入库，仅供实验室观察）。
- 后端→设备：`ota/command`、`command`、`reminder/command`（不 retain）、`settings`（retain）。
- 在线判定：retained online + LWT offline + 30 s 心跳 + 90 s 无消息兜底。
- App：REST `/api/v1/app` 取历史/设置/语音；MQTT over WebSocket 用每用户凭证只订阅 `smartbottle/v1/app/u/{user_id}/#`，不订阅设备 topic。
- 瓶底 BLE → 基座 Wi-Fi：产品口径已定，但仓库没有 BLE 桥接固件；真实瓶底 S3 先用串口/MQTT 直连。C3 仅 legacy。

### 4.2 实验室替代链路

```mermaid
flowchart LR
  W["Wokwi / 真板固件"] -- "SBJSON 串口" --> BR["sb-sim bridge"]
  SIM["sb-sim 虚拟设备"] -- MQTT --> MQ["Mosquitto"]
  BR -- MQTT --> MQ
  CAM["posture_lab"] -- "events JSONL" --> PBR["bridge --format posture-events"]
  PBR -. "lab/posture" .-> MQ
  MQ --> BE["FastAPI"] --> DB[("SQLite")] --> AD["Admin"]
  MQ -. "lab/telemetry<br/>后端不订阅" .-> LOG[("JSONL / mosquitto_sub")]
```

## 5. 模拟替换矩阵

| 真实段 | 本机替代 | 能验证 | 不能验证 |
| --- | --- | --- | --- |
| TDS/浊度/温度传感器 | Wokwi 电位器/DS18B20；`sb-sim` 合成值 | 采样、换算、序列化、上报、标定流程 | 探头精度/漂移/长期泡水 |
| ADS1115 | 真板 ADS1115；Wokwi 用 ESP32 ADC | 面包板 I2C/量程 | Wokwi 的 ADS1115 时序 |
| HX711/应变片 | Wokwi HX711；真板实测 | 读数、去皮、线性 | 机械结构/长期漂移 |
| S3 Wi-Fi | 串口桥 | MQTT 协议/状态机 | RF/天线/功耗 |
| OTA flash | `sb-sim` | 后端状态机/重试/补发 | 真实 flash 写入/回滚 |
| OV2640 摄像头 | Mac 摄像头 `posture_lab` | MediaPipe 算法/特征/统计 | 画质/机位/端侧推理 |
| BLE→基座 | S3 串口/MQTT 直连 | 设备管理/遥测 | BLE 协议/连接 |
| App | Flutter Mock | UI | App-后端-设备全链路 |

## 6. 速查

- MQTT：`127.0.0.1:1883`（实验室只绑 loopback）；WebSocket 入口 `ws://<host>:8080/mqtt`（生产网关）。
- 管理后台/API：`http://127.0.0.1:8080`；admin 容器 `127.0.0.1:3000`。
- 设备账号：`device` / `MQTT_DEVICE_PASSWORD`（只从 `deploy/.env` 读取，不写入文档）。
- 设备 ID 规则：`^[a-z0-9][a-z0-9_-]{2,63}$`。
