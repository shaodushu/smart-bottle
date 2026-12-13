# Hardware Lab · 硬件模拟实验室

在本机把「设备上线 / 心跳 / 遥测 / OTA / 坐姿」跑起来，不依赖真机。完整调研结论、能力矩阵与限制见 [`docs/hardware-simulation/README.md`](../../docs/hardware-simulation/README.md)。

接线图：真实 [`real-dock-s3-wiring.svg`](../../docs/hardware-simulation/real-dock-s3-wiring.svg) / [`real-base-s3-wiring.svg`](../../docs/hardware-simulation/real-base-s3-wiring.svg) · 上板指南 [`real-hardware-guide.md`](../../docs/hardware-simulation/real-hardware-guide.md)。全部 ESP32 统一 S3；C3 仅 legacy。

## 四条链路

| 链路 | 运行位置 | 入口 |
| --- | --- | --- |
| 云端 MQTT 假设备 | Mac | `lab.sh sim dock` / `sim base` |
| 固件/GPIO（Wokwi 网页 / VS Code / CLI） | 浏览器或 VS Code + 串口桥 | `firmware/desk-dock-s3/diagram.json` + `sketch.ino`；实时 VS Code 工程 `wokwi_vscode/`；指南 [`wokwi-web.md`](../../docs/hardware-simulation/wokwi-web.md) |
| 实物面包板 | 真机 | 接线见 [`docs/hardware-simulation/wiring.md`](../../docs/hardware-simulation/wiring.md) |
| Mac 摄像头姿态 | Mac | `lab.sh posture` / `tools/posture_lab` |

## 快速开始

```bash
cd /Users/baymax/Code/smart-bottle

# 1. 起本机 Compose（只绑 127.0.0.1）
./tools/hardware_lab/scripts/lab.sh up

# 2. 当前真机模式：只跑 s3cam-posture-01（不要再启动 sim dock/base）
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --source stdin --hold --presence --synthesize-hello \
  --weight-url http://192.168.2.174:81 --weight-interval 1 \
  --tds-url http://192.168.2.174:81 --tds-interval 5 \
  --audio-url http://192.168.2.174:81 --audio-clip-dir /tmp/sbclips \
  --drink-detect --drink-on-scale --calibration-error-g 0.1 --heartbeat-interval 3

# 3. 看 retained 在线状态
./tools/hardware_lab/scripts/lab.sh status

# 4. Wokwi for VS Code：有 secrets.h 时固件直连云 broker（方案 B，不用本步）；
#    纯串口模式才需要 RFC2217 实时桥（或网页日志回放）
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source serial:rfc2217://localhost:4000 --idle-timeout 60 --hold

# 5. 或回放通用串口日志
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id lab-dock-01 --model desk-dock-s3 \
  --source file:../device_sim/samples/desk-dock-serial.jsonl --hold
```

管理后台：<http://127.0.0.1:3000>（或网关 <http://127.0.0.1:8080>）；健康检查：<http://127.0.0.1:8080/healthz>。

> 坐姿链路需要 `posture_lab`，并把 bridge 换成 `--format posture-events --source file:../posture_lab/data/events/<session>.jsonl --follow`；同一 `device_id` 不能同时跑两条 bridge。完整命令见 `start-hardware` 技能。

## 串口桥协议

固件每行输出一个 JSON（推荐加 `SBJSON:` 前缀，便于和启动日志区分）：

```text
SBJSON:{"type":"hello","model":"desk-dock-s3","fw_version":"0.1.0","chip":"esp32s3","name":"Wokwi 桌面基座"}
SBJSON:{"type":"heartbeat","weight_g":412,"calibration_error_g":1.2}
SBJSON:{"type":"telemetry","readings":{"weight_g":412,"tds_ppm":138,"water_temp_c":25.1}}
SBJSON:{"type":"ota/progress","task_id":"...","attempt":1,"state":"downloading","progress":42}
SBJSON:{"type":"ota/result","task_id":"...","attempt":1,"state":"success"}
```

- `hello/status/heartbeat/ota/*` → 标准 `smartbottle/v1/devices/{id}/...`。
- `telemetry/sensor` → `.../lab/telemetry`（后端不订阅，仅 `mosquitto_sub` 观察/JSONL 记录）。
- `posture-events` 模式读取 `tools/posture_lab/data/events/*.jsonl`，只转发 `round_labeled`/`alert` 到 `.../lab/posture`。
- 串口桥不实现 OTA；收到 `ota/command` 默认快速回报 `ota_unsupported`。OTA 请用 `sb-sim run` 验证。

## 固件目录

```text
firmware/desk-dock-s3/   ESP32-S3 DevKitC-1 + HX711 + SSD1306 + DS18B20 + 电位器 + HC-SR04
firmware/bottle-base-s3/ ESP32-S3 + ADS1115（TDS/浊度）+ DS18B20（真实瓶底）
firmware/bottle-base-c3/ legacy；真实产品不再使用 C3
```

Wokwi 网页/VS Code：打开 [S3 项目](https://wokwi.com/projects/482635302091211777) 或导入 `diagram.json`/`sketch.ino`。网页保存串口日志回放；VS Code 有两条路径——`wokwi_vscode/` + RFC2217 实时桥，或放 `secrets.h` 后固件自己连云端 `ws://175.24.165.179:8080/mqtt`（方案 B，Wokwi 虚拟 WiFi 免费、公共网关只出站，不需要 bridge；云端 1883 未对公网开放）。网页项目文件公开，不能放 `secrets.h`。详见 [`wokwi-web.md`](../../docs/hardware-simulation/wokwi-web.md) 和 `wokwi_vscode/README.md`。真板烧录同一份 sketch，按需打开 `USE_ADS1115`；`USE_WIFI_MQTT` 由 `secrets.h` 是否存在自动决定，凭据只放本地 `secrets.h`。

## 数据

`tools/hardware_lab/data/` 已 gitignore，用于串口日志、JSONL、CSV。不要提交密码、真实设备凭据或公网 IP。
