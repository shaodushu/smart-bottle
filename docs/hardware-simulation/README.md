# 硬件模拟环境（Hardware Simulation）

回答三个问题并给出可执行入口：

1. **当前 Mac 能不能模拟硬件设备？** 能模拟「云端设备行为」和「部分固件外设」，不能凭空模拟真实传感器精度与摄像头/无线充/BLE。
2. **能模拟哪些设备？** `desk-dock-s3`（桌面基座）、`bottle-base-c3`（检测底座）、Mac 摄像头姿态；ESP32-CAM/OV2640 不在 Wokwi 支持范围。
3. **设备线路走线？** 硬件线束/面包板逐针见 [`wiring.md`](wiring.md)；数据链路见下文。

## 能力矩阵

| 层级 | 本机做法 | 能验证 | 不能验证 |
| --- | --- | --- | --- |
| 云端 MQTT 假设备 | `sb-sim run`（`tools/device_sim`） | 上线/LWT、心跳、双模型、OTA 状态机、离线补发、失败重试 | 真实传感器、真实 flash 写入 |
| 固件/GPIO 仿真 | Wokwi + `sb-sim bridge` | 固件编译、GPIO/I2C/ADC 逻辑、OLED、JSON 上报、串口桥 | OV2640 成像、ADS1115 时序、RF/功耗 |
| 实物面包板 | 同一份 Arduino sketch | 真实 TDS/浊度/称重/温度、ADS1115、Wi-Fi | （需硬件） |
| Mac 摄像头姿态 | `tools/posture_lab` | MediaPipe 关键点、坐姿分类、CSV/统计 | 立板摄像头几何、端侧 S3 推理 |
| Espressif QEMU | 可选，不推荐主路径 | 固件逻辑/GDB | 无 Wi-Fi/I2C/I2S/摄像头 |

## 能模拟的型号

| 型号 | 云端 MQTT | Wokwi | 面包板 | 备注 |
| --- | --- | --- | --- | --- |
| `desk-dock-s3` | ✅ `lab.sh sim dock` | ✅ `firmware/desk-dock-s3/` | ✅ | HX711/OLED/DS18B20/电位器/HC-SR04 |
| `bottle-base-c3` | ✅ `lab.sh sim base` | ✅ `firmware/bottle-base-c3/` | ✅ | 串口替代 BLE；水质传感器 |
| ESP32-CAM / OV2640 | ❌ | ❌ | 需模组 | 用 `posture_lab` 替代算法验证 |

## 快速开始

```bash
cd /Users/baymax/Code/smart-bottle

./tools/hardware_lab/scripts/lab.sh up          # 本机 Compose，只绑 127.0.0.1
./tools/hardware_lab/scripts/lab.sh sim dock --demo-events   # 终端 1
./tools/hardware_lab/scripts/lab.sh sim base --demo-events   # 终端 2
./tools/hardware_lab/scripts/lab.sh status      # 看 retained 状态
```

管理后台 <http://127.0.0.1:8080>；健康检查 <http://127.0.0.1:8080/healthz>。

串口桥（Wokwi 日志/真板 USB）：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:samples/wokwi-dock-serial.jsonl --hold
```

OTA 回归：

```bash
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-dock-01 --full
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-base-01 --model bottle-base-c3 --full
```

## Wokwi CLI 固件仿真（可选主演示）

需要数据来自 Wokwi 固件而不是 `sb-sim run` 时，使用：

```bash
./tools/hardware_lab/wokwi_cli/run_demo.sh start
```

- 固件经 PlatformIO 编译，Wokwi CLI 跑仿真，串口 stdout 管道进 `sb-sim bridge`，设备以 `wokwi-dock-01` 出现在后端/App。
- 设备/水质/重量/喝水来自固件；坐姿/提醒回执由 bridge 合成。
- Wokwi 免费 CI 单次 5 分钟且有月度配额；配额用尽后脚本会报错退出。
- 详见 `tools/hardware_lab/wokwi_cli/README.md` 和技能 `wokwi-cli-demo`。

## 数据链路（当前实现）

```mermaid
flowchart LR
  SIM["sb-sim<br/>desk/base"] -- MQTT --> MQ["Mosquitto<br/>127.0.0.1:1883"]
  FW["Wokwi / 真板固件"] -- "SBJSON 串口" --> BR["sb-sim bridge"]
  BR -- MQTT --> MQ
  CAM["posture_lab"] -- "events JSONL" --> PBR["bridge --format posture-events"]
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
- 业务事件：`drink`（喝水）、`posture`（坐姿）、`water`（水质测量）、`reminder`（提醒回执）；后端入库并通过 `smartbottle/v1/app/{device_id}/state` 推给 App。
- `sb-sim run --demo-events` 周期产生喝水/坐姿事件，并响应 `measure_water`/`posture_check`/`reminder/command`。
- 传感器原始流/高频读数：`.../lab/telemetry`（后端仍不订阅，仅供 `mosquitto_sub`/JSONL 观察）。
- 坐姿：`posture_lab` 的 `round_labeled` 由 `sb-sim bridge` 转成正式 `posture` 事件（带该轮 score）。
- App：REST `/api/v1/app` 取历史/设置/语音，MQTT over WebSocket 订阅 `smartbottle/v1/app/#` 实时刷新；不订阅设备 topic。

## 当前限制

- **无真机**：面包板部分交付固件/接线/标定清单，验收状态为「未验证」。
- **Wokwi 无 OV2640/ADS1115 官方件**：摄像头用 Mac `posture_lab`；ADS1115 在 Wokwi 用 ESP32 ADC + 电位器替代。
- **Wokwi 免费版不能访问本机 MQTT**：默认串口桥；私有网关/SLB 隧道不作为默认。
- **BLE 未实现**：瓶底 C3 在实验室直连 MQTT，代替 BLE→基座。
- **App 已接入真实数据**：`USE_MOCK=false` 走 `/api/v1/app` + app MQTT state；Mock 模式仍是 `USE_MOCK=true` 的默认。
- **固件本地不能编译**：本机没有 arduino-cli；Wokwi 在线编译，或按 README 安装后编译。

## 安全

- `deploy/.env`、`deploy/mosquitto/passwd`、固件 `secrets.h` 均已 gitignore；本文档与示例不含真实密码/IP。
- 实验室 Compose 只绑 `127.0.0.1`（`deploy/compose.lab.yaml`）；真机联调再按需放开。
- 不要把 Wokwi 项目接到公网 broker；默认串口桥不出公网。
