---
name: hardware-lab
description: 智能水杯硬件模拟实验台：启动本机 Compose、双型号 sb-sim、Wokwi 串口桥、设备水质/电量/趋势展示、OTA 拒绝演示与验收排障。
---

# 硬件模拟实验台（smart-bottle）

没有真机时，用本机 MQTT + 双型号模拟器 + Wokwi/串口桥验证设备在线、心跳、水质、OTA 与后台展示。

## 快速开始

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh up          # Compose，只绑 127.0.0.1
./tools/hardware_lab/scripts/lab.sh sim dock --demo-events   # sim-dock-01，含喝水/坐姿事件与命令响应
./tools/hardware_lab/scripts/lab.sh sim base    # sim-base-01 / bottle-base-c3（138 ppm / 0.8 NTU）
./tools/hardware_lab/scripts/lab.sh status
```

App 真实模式：`USE_MOCK=false` + `API_TOKEN` + `MQTT_APP_PASSWORD`，REST 走 `/api/v1/app`，MQTT 只订阅 `smartbottle/v1/app/{device_id}/state`；完整契约见 `docs/device-management/app-api.md`。

管理后台：<http://127.0.0.1:8080>；健康检查：`/healthz`。

## 四层替身

| 层级 | 入口 | 说明 |
| --- | --- | --- |
| 云端 MQTT 假设备 | `lab.sh sim dock\|base` | `tools/device_sim`，在线/心跳/OTA，水质字段随 heartbeat 入库 |
| 固件/GPIO | `tools/hardware_lab/firmware/*` | Wokwi ESP32-S3/C3；无 OV2640/ADS1115 |
| 实物面包板 | 同上一份 sketch | 按 `docs/hardware-simulation/wiring.md` 接线；真板 `USE_ADS1115=1` |
| Mac 摄像头姿态 | `tools/posture_lab` | MediaPipe；`lab.sh posture` 跑 11 项测试 |

## Wokwi

- S3 桌面基座：<https://wokwi.com/projects/482635302091211777>
- C3 检测底座：<https://wokwi.com/projects/482635315631474689>
- 本地工程：`tools/hardware_lab/firmware/{desk-dock-s3,bottle-base-c3}/`
- ESP32-S3 串口监视器必须显式接 `$serialMonitor` TX/RX，并同时写 `Serial0`；HX711 不要用阻塞式 `tare()`。

## 串口桥

固件每行输出 `SBJSON:{...}`。桥把 `hello/status/heartbeat/ota/*` 发到标准 topic，`telemetry` 发到 `.../lab/telemetry`：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:../device_sim/samples/wokwi-dock-serial.jsonl \
  --replay-delay-ms 300 --hold
```

- `--source` 支持 `stdin`、`file:`、`serial:/dev/cu.usbmodem...`。
- 桥不实现 OTA：收到 `ota/command` 默认回报 `failed/ota_unsupported`；用 `sb-sim run` 验证真实 OTA。
- 同一 `device_id` 只能有一个进程（MQTT `client_id` 冲突会反复离线）。

## 水质状态与趋势

`heartbeat` 可选字段：`water_temp_c`、`tds_ppm`、`turbidity_ntu`、`battery_pct`、`distance_cm`。

- 后端存储到 `devices` / `device_heartbeats`，启动时自动 `ALTER TABLE` 补列（`server/app/db/session.py`）。
- 设备详情「设备信息与硬件状态」显示水温/TDS/浊度/电量/距离/重量/校准误差；TDS 按 300/500 ppm 分好/中/差。
- 下方「水质趋势（最近心跳）」用最近 60 条心跳画 TDS/浊度 Sparkline；心跳表也有水质列。
- 示例：`sim-base-01` = 25.0 °C / 138 ppm（好）/ 0.8 NTU / 86%；`wokwi-base-01` 默认 1334 ppm / 2075.7 NTU（手动拖电位器可变）。

## OTA 演示

- 正常 OTA：`lab.sh e2e --device-id e2e-dock-01 --full`；C3 加 `--model bottle-base-c3 --device-id e2e-base-01`。
- Wokwi 桥拒绝 OTA：对 `wokwi-dock-01`/`wokwi-base-01` 创建部署，预期 `failed` + `ota_unsupported`。

## 验收

```bash
cd server && uv run ruff check app tests && uv run pytest -q          # 26 tests
cd admin && npm run lint && npm run build
cd tools/device_sim && uv run python -m unittest discover -s tests -v # 9 tests
cd tools/posture_lab && .venv/bin/python -m pytest -q                 # 11 tests
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 --timeout 90
```

## 常见坑

- 本机 Docker Hub 不可达：`lab.sh` 已固定 daocloud 的 nginx/mosquitto 镜像。
- host 跑 E2E 必须 `MQTT_HOST=127.0.0.1`；`lab.sh e2e` 已处理。
- `deploy/.env`、`deploy/mosquitto/passwd`、`firmware/**/secrets.h` 都是本地 secret，不要提交/打印。
- 端口冲突：8080/1883/3000 只绑 loopback；先 `lsof -nP -iTCP:<port>`。
- Wokwi 免费版不能连本机 MQTT；用串口桥，不要用公网 broker。
- Wokwi CLI 固件仿真（替代 `sb-sim run` 假设备）见技能 `wokwi-cli-demo` 和 `tools/hardware_lab/wokwi_cli/`；免费 CI 单次 5 分钟。

## 边界

- 已验证：双型号云端模拟、Wokwi S3/C3 在线编译/运行、串口桥、OTA 拒绝、双模型 OTA E2E、管理端水质展示/趋势、App REST+app MQTT 联调（本机与云端）、提醒调度/命令回执、Wokwi CLI 固件经 bridge 接入 App、HX711 重量触发喝水事件、电位器 `position` 程序化调值、后端 26 tests、admin build。
- 未验证：真板面包板、OV2640/BLE/无线充/音频、真实 OTA flash。
- 详细材料：`docs/hardware-simulation/`；Obsidian 归档：`docs/obsidian/硬件模拟环境.md`。
