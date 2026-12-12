# 硬件模拟环境（Hardware Simulation）

回答三个问题并给出可执行入口：

1. **当前 Mac 能不能模拟硬件设备？** 能模拟「云端设备行为」和 Wokwi 固件外设，不能凭空模拟真实传感器精度与无线充/BLE。
2. **能模拟哪些设备？** `desk-dock-s3`（Wokwi 网页/真板）、`bottle-base-c3`（legacy profile）、Mac 摄像头姿态、**真板 ESP32-S3-N16R8-CAM 的 OV2640 HTTP 流**；OV2640/音频不在 Wokwi 范围。
3. **设备线路走线？** 真实 S3 接线见 [`wiring.md`](wiring.md) 与 [`real-hardware-guide.md`](real-hardware-guide.md)；数据链路见下文。

## 接线图 / 真实硬件

- 真实两块 S3 板：[`real-dock-s3-wiring.svg`](real-dock-s3-wiring.svg) / [HTML](real-dock-s3-wiring.html)、[`real-base-s3-wiring.svg`](real-base-s3-wiring.svg) / [HTML](real-base-s3-wiring.html)
- 单板验证（一块 S3-CAM 接全部外设）：[`接入清单与接线图纸.html`](接入清单与接线图纸.html) —— 已购/待补清单、接线图、上电流程、待确认项
- Wokwi 手搭接线：[`Wokwi接线安装指南.html`](Wokwi接线安装指南.html) —— 零件对照、逐针接线表、运行验证与常见坑；当前阶段用 `desk-dock-s3/diagram-stage1-no-oled.json`（不接 OLED），完整版 `diagram.json` 留给后续显示阶段
- 上板指南：[`real-hardware-guide.md`](real-hardware-guide.md) · 单一事实源：[`hardware-connection-manifest.yaml`](hardware-connection-manifest.yaml)
- **真实 ESP32 统一为 ESP32-S3**；C3 仅 legacy。虚拟硬件使用 Wokwi 网页。

## 能力矩阵

| 层级 | 本机做法 | 能验证 | 不能验证 |
| --- | --- | --- | --- |
| 云端 MQTT 假设备 | `sb-sim run`（`tools/device_sim`） | 上线/LWT、心跳、双模型、OTA 状态机、离线补发、失败重试 | 真实传感器、真实 flash 写入 |
| 固件/GPIO 仿真 | Wokwi 网页 + `sb-sim bridge`；VS Code 固件可直连云 MQTT | 固件编译/运行、GPIO/I2C/ADC、OLED、串口 JSON 上报、Wi-Fi 出站 | ADS1115 时序、OV2640/音频、RF/功耗、入站连接 |
| 实物面包板 | 同一份 Arduino sketch | 真实 TDS/浊度/称重/温度、ADS1115、Wi-Fi | （需硬件） |
| Mac 摄像头姿态 | `tools/posture_lab` | MediaPipe 关键点、坐姿分类、CSV/统计 | 立板摄像头几何、端侧 S3 推理 |
| 真板 OV2640 取流 | `firmware/camera-stream-s3` + `posture_lab --stream-url` | OV2640 初始化/JPEG/MJPEG（640×480）、Wi-Fi 出图、Mac 侧识别 | 端侧 S3 推理、Wokwi 仿真 |

## 能模拟的型号

| 型号 | 云端 MQTT | Wokwi 网页 | 面包板 | 备注 |
| --- | --- | --- | --- | --- |
| `desk-dock-s3` | ✅ `lab.sh sim dock` | ✅ [S3 项目](https://wokwi.com/projects/482635302091211777) | ✅ | HX711/OLED/DS18B20/电位器/HC-SR04 |
| `bottle-base-c3` | ✅ `lab.sh sim base` | legacy | ✅ | C3 仅 legacy；真实瓶底用 `bottle-base-s3` |
| ESP32-CAM / OV2640 | ❌ | ❌ | 需模组 | 真板走 `camera-stream-s3`（Wi-Fi MJPEG）+ `posture_lab --stream-url`；Wokwi 无此器件 |

## 快速开始

当前本机是真机模式：后台只保留 `s3cam-posture-01`（「智能水杯真机」），不要启动 `sim dock/base`。

```bash
cd /Users/baymax/Code/smart-bottle

./tools/hardware_lab/scripts/lab.sh up          # 本机 Compose，只绑 127.0.0.1
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --source stdin --hold --presence --synthesize-hello \
  --weight-url http://192.168.2.174:81 --weight-interval 1 --heartbeat-interval 3 \
  --tds-url http://192.168.2.174:81 --tds-interval 5 \
  --calibration-error-g 0.1 --drink-detect
./tools/hardware_lab/scripts/lab.sh status      # 看 retained 状态
```

模拟器回归（当前真机模式不要启动）：

```bash
./tools/hardware_lab/scripts/lab.sh sim dock --demo-events   # 终端 1
./tools/hardware_lab/scripts/lab.sh sim base --demo-events   # 终端 2
```

管理后台 <http://127.0.0.1:8080>；健康检查 <http://127.0.0.1:8080/healthz>。

Wokwi 网页固件仿真：打开 [S3 项目](https://wokwi.com/projects/482635302091211777)（或导入 `firmware/desk-dock-s3/diagram.json` + `sketch.ino`），运行后复制/保存串口日志，再回放：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:/tmp/wokwi-dock.log --replay-delay-ms 200 --hold
```

Wokwi 网页不能直连本机 MQTT；详见 [`wokwi-web.md`](wokwi-web.md)。**Wokwi for VS Code / 真板**则不需要 bridge：放了 `secrets.h` 固件会自己经 `ws://175.24.165.179:8080/mqtt` 连云 broker（Wokwi 虚拟 WiFi 免费、公共网关只出站），见 `tools/hardware_lab/wokwi_vscode/README.md`。

串口桥（真板 USB/回放）：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id lab-dock-01 --model desk-dock-s3 \
  --source file:samples/desk-dock-serial.jsonl --hold
```

OTA 回归：

```bash
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-dock-01 --full
# legacy C3 回归（不再作为真实路径）
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-base-01 --model bottle-base-c3 --full
```

## 数据链路（当前实现）

```mermaid
flowchart LR
  SIM["sb-sim<br/>desk/base"] -- MQTT --> MQ["Mosquitto<br/>127.0.0.1:1883"]
  FW["Wokwi / 真板固件"] -- "SBJSON 串口" --> BR["sb-sim bridge"]
  BR -- MQTT --> MQ
  CAM["posture_lab"] -- "events JSONL" --> PBR["bridge --format posture-events"]
  S3CAM["ESP32-S3-CAM<br/>OV2640 MJPEG"] -- "HTTP /stream \| /jpg" --> CAM
  PBR -. "lab/posture" .-> MQ
  MQ -- status/heartbeat/hello/ota --> BE["FastAPI :8080"]
  BE --> DB[("SQLite")]
  BE --> AD["Next.js 管理后台 :8080"]
  BE -- "ota/command + 签名 URL" --> MQ
  BE -- "app state (retained)" --> MQ
  APP["Flutter App"] -- "REST /api/v1/app" --> BE
  MQ -- "smartbottle/v1/app/*" --> APP
```

- 标准 topic：`smartbottle/v1/devices/{device_id}/{status,heartbeat,hello,ota/*,drink,posture,water,reminder,command/result}`。
- `heartbeat` 可带可选硬件字段：水温、TDS、浊度、电量、距离、重量/校准误差；后端会存储并在设备详情/心跳历史展示。
- 业务事件：`drink`（喝水）、`posture`（坐姿）、`water`（水质测量）、`reminder`（提醒回执）；后端入库并通过 `smartbottle/v1/app/u/{user_id}/{device_id}/state` 推给 App。
- `sb-sim run --demo-events` 周期产生喝水/坐姿事件，并响应 `measure_water`/`posture_check`/`reminder/command`。
- 传感器原始流/高频读数：`.../lab/telemetry`（后端仍不订阅，仅供 `mosquitto_sub`/JSONL 观察）。
- 坐姿：`posture_lab` 的 `round_captured`/`round_labeled` 由 `sb-sim bridge --format posture-events` 转成正式 `posture` 事件（带该轮 score）；无人值守用 `posture_lab --auto-rounds N`，摄像头可以是 Mac 内置或真板 `camera-stream-s3` 的 `/stream`。
- App：REST `/api/v1/app` 取历史/设置/语音，MQTT over WebSocket 用登录返回的每用户凭证订阅 `smartbottle/v1/app/u/{user_id}/#` 实时刷新；不订阅设备 topic。

## 当前限制

- **无真机**：面包板部分交付固件/接线/标定清单，验收状态为「未验证」。
- **Wokwi 网页不能访问本机 MQTT**：串口日志回放是快照/延迟链路，不是实时设备。VS Code 模拟器里固件可直连云 broker（方案 B），但那要求 `secrets.h`；网页项目文件公开，不能放凭证。
- **Wokwi 无 OV2640/音频/ADS1115**：摄像头用真板 `camera-stream-s3` 或 Mac 摄像头 + `posture_lab`；ADS1115 用 ESP32 ADC + 电位器替代。
- **BLE 未实现**：真实瓶底 S3 先用串口/MQTT 直连；BLE→基座仍无桥接固件。C3 仅 legacy。
- **App 已接入真实数据**：`USE_MOCK=false` 后邮箱+密码登录，走 `/api/v1/app` + 每用户 MQTT state（`smartbottle/v1/app/u/{user_id}/…`）；Mock 模式仍是 `USE_MOCK=true` 的默认。
- **固件编译**：Wokwi 网页在线编译；真板按 Arduino CLI/PlatformIO 编译。

## 安全

- `deploy/.env`、`deploy/mosquitto/data/dynamic-security.json`（在 `mosquitto_data` 卷里）、固件 `secrets.h` 都是本地 secret；本文档与示例不含真实密码/IP。
- 实验室 Compose 只绑 `127.0.0.1`（`deploy/compose.lab.yaml`）；真机联调再按需放开。
- 不要把 Wokwi 项目接到公网 broker；默认串口桥不出公网。
