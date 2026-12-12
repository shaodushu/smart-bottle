# 设备模拟器 sb-sim

没有真实 ESP32 固件时，用模拟设备验证 MQTT 在线状态与 OTA 全链路；或用串口桥把 Wokwi/真板固件的 JSON 行转成 MQTT 设备。

## 安装

```bash
cd tools/device_sim
uv sync
```

## 生成测试固件

```bash
uv run sb-sim make-firmware --version 1.1.0 --model desk-dock-s3 --out /tmp/dummy-1.1.0.bin
```

生成的文件带 ESP magic `0xE9` 和版本头，**不可启动**，只用于后台/模拟器链路验证。管理后台上传这个文件即可。

## 运行虚拟设备

```bash
export MQTT_DEVICE_PASSWORD='与 deploy/.env 一致'
uv run sb-sim run \
  --device-id sim-dock-01 \
  --model desk-dock-s3 \
  --firmware 1.0.0 \
  --mqtt-host 127.0.0.1 --mqtt-port 1883 \
  --mqtt-username device \
  --heartbeat-interval 5 \
  --download-base-url http://127.0.0.1:8080
```

检测底座（水质字段随 heartbeat 上报，后端设备详情会展示）：

```bash
uv run sb-sim run \
  --device-id sim-base-01 --model bottle-base-c3 \
  --firmware 1.0.0 --mqtt-host 127.0.0.1 --mqtt-username device \
  --heartbeat-interval 5 --download-base-url http://127.0.0.1:8080 \
  --lab-telemetry water --lab-interval 5
```

可选参数：

- `--name`：覆盖 `hello.name`。
- `--weight-g` / `--calibration-error-g`：桌面基座重量遥测。
- `--water-temp-c` / `--tds-ppm` / `--turbidity-ntu` / `--battery-pct`：检测底座水质遥测。
- `--lab-telemetry none|water|all`：额外发布 `.../lab/telemetry`（后端不订阅，仅 `mosquitto_sub`/JSONL 观察）。
- `--lab-interval`：lab 遥测间隔秒数。

## 串口桥（Wokwi / 真板）

固件每行输出一个 JSON（推荐 `SBJSON:` 前缀）：

```text
SBJSON:{"type":"hello","model":"desk-dock-s3","chip":"esp32s3","fw_version":"0.1.0","name":"Wokwi 桌面基座"}
SBJSON:{"type":"heartbeat","weight_g":412,"calibration_error_g":1.2}
SBJSON:{"type":"telemetry","readings":{"weight_g":412,"tds_ppm":138}}
```

回放文件：

```bash
uv run sb-sim bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:samples/desk-dock-serial.jsonl --hold
```

真板串口：

```bash
uv run sb-sim bridge \
  --device-id breadboard-dock-01 --model desk-dock-s3 \
  --source serial:/dev/cu.usbmodem1101 --baud 115200 --hold
```

姿势事件（`tools/posture_lab/data/events/*.jsonl`）：

```bash
uv run sb-sim bridge \
  --device-id lab-posture-01 --format posture-events \
  --source file:../posture_lab/data/events/<session>.jsonl --once
```

桥的规则：

- `hello/status/heartbeat/ota/progress/ota/result` → 标准 `smartbottle/v1/devices/{id}/...`。
- `telemetry/sensor` → `.../lab/telemetry`；`posture-events` 的 `round_labeled/alert` → `.../lab/posture`。
- 桥不实现 OTA；收到 `ota/command` 默认快速回报 `failed/ota_unsupported`（`--ota-policy ignore` 可关闭）。
- `--audio-url http://<板子IP>`：收到 `reminder/command` 时先播报再回 `reminder action=spoken`；播放失败回 `skipped/audio_unavailable`。不配此参数则维持原来的模拟回执。
  - 默认调真板 `GET /play?scene=&volume=`（内置提示音），音量取设备 settings。
  - `--tts`：用 macOS `say` 合成中文语音（默认音色 `Tingting`，文本可用 `--tts-drink-text` / `--tts-posture-text` 改），`afconvert` 转 16 kHz 单声道 PCM，再由 bridge 起临时 HTTP 服务、调真板 `GET /playurl?url=&volume=` 流式播放。板子固件需支持 `/playurl`（`camera-stream-s3` 已实现）。
  - `--audio-clip-dir <dir>`：优先播放预置的 `<dir>/drink.wav`、`<dir>/posture.wav`（16-bit PCM，推荐 16 kHz 单声道）；缺文件时回落到 `--tts`。可用 `./tools/hardware_lab/scripts/make_voice_clips.sh` 生成默认可选项。
  - 播放走 LAN：bridge 自动探测本机对板子方向的内网 IP，也可 `--audio-serve-host` 指定；`--audio-timeout` 默认 15 s（覆盖整段语音）。
  - `--slouch-remind`：`posture-events` 格式下收到 `kind=slouch` 的轮次立即播报 posture 语音（本地联动，不经后端定时器）；`--slouch-cooldown` 控制最小间隔（默认 15 s）。真板 HTTP 单客户端，需把 `--audio-url` 指到固件的**音频专用端口 81**（`http://<板子IP>:81`），否则 `/stream` 被 posture_lab 占用时 `/playurl` 会超时。
- `--weight-url http://<板子IP>:81`：轮询真板 HX711 的 `GET /weight`（`--weight-interval` 默认 5 s），把四舍五入的 `weight_g` 写进 periodic heartbeat。后台 `devices.weight_g` / `device_heartbeats` 和 App 的 `device.weight_g` 都读这个值。基址可带不带 `/weight` 均可。
- `--no-water`：本板没有 TDS/温度/浊度传感器。关闭 profile 的占位水质字段（25 °C / 138 ppm / 0.8 NTU / 86%），heartbeat 中这些键为 `null`/省略；`measure_water` 命令回 `ok:false, error=water_sensor_unavailable`，不再伪造读数。
- `--drink-detect`（需同时配 `--weight-url`）：用同一份称重样本检测喝水：
  - 稳定载重 ≥ `--drink-min-weight-g`（默认 10 g）持续 `--drink-stable-seconds`（默认 3 s）后记基线；
  - 重量掉到阈值以下视为“端起”；放回后比基线少 ≥ `--drink-trigger-g`（默认 15 g）发 `drank`（1 g≈1 ml），多 ≥ 15 g 发 `refill`，差值在 `--drink-tolerance-g`（默认 5 g）内视为“端起没喝”不记；
  - **默认必须真实端起再放回才结算**；不端起、直接在秤上稳定增减只更新基线，避免拿下砝码/往秤上放东西被误判为喝水；
  - 不端起、直接在秤上喝/倒时加 `--drink-on-scale`：纯按稳定重量差记账，**不要求端起，也不再套用 10 g 端起阈值**；减少 ≥15 g 记 `drank`，增加 ≥15 g 记 `refill`。此时加减砝码也等同于加水/喝水（本机真机当前即此模式）；
  - 持续离开 ≥ `--drink-away-minutes`（默认 20 min）发 `away` 并重置基线（仅默认端起/放回模式）。
  - 事件发到 `smartbottle/v1/devices/{id}/drink`，后端写 `drink_events`，App 首页/喝水页读取；bridge 日志打印 `drink baseline/lifted/drank/refill/away`。
- `--calibration-error-g 0.1`：把实测空载误差写进 heartbeat 的 `calibration_error_g`。

真机示例（2026-12-12 起本机后台只保留这一台真机，5 台模拟设备已删除、占位水质已清空）：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --source stdin --hold --presence --synthesize-hello \
  --weight-url http://192.168.2.174:81 --weight-interval 1 \
  --heartbeat-interval 3 --calibration-error-g 0.1 \
  --no-water --drink-detect --drink-on-scale \
  --audio-url http://192.168.2.174:81 --audio-clip-dir /tmp/sbclips
```

本机真机实际用法是“不端起、直接在秤上喝/倒”，所以示例带 `--drink-on-scale`；此时任何稳定增减都按水记账。若改用端起/放回流程，去掉该参数即可。

同一 device_id 只能跑一个 bridge（MQTT client_id 相同会互踢）；已有 posture-events bridge 时把 `--weight-url`、`--no-water`、`--drink-detect` 加到它上面即可一条桥同时发坐姿、重量和喝水事件。

- `--dry-run` 只打印 topic/payload；`--jsonl` 落盘；`--replay-delay-ms` 控制回放节奏；`--hold` 输入结束后保持在线。

## 故障与离线验证

- `--ota-fail-mode sha256`：下载完成但故意校验失败，后端应显示 failed；之后可重试。
- `--ota-fail-mode http`：直接模拟下载失败。
- `--ota-fail-mode timeout`：不回报，用于观察后端超时（默认 30min，较长）。
- 直接 `Ctrl-C`/`kill` 进程：broker 检测断线并发布 LWT，后台显示离线；重新启动即模拟设备重新上线并补发 pending 任务。
- 也可在后台先创建部署（设备离线），再启动模拟器验证补发。
- 同一 `device_id` 不要同时跑两个进程（`client_id` 冲突会反复离线）。

## 测试

```bash
uv run python -m unittest discover -s tests -v   # 40 tests
```

## Topic

见 [docs/device-management/mqtt-contract.md](../../docs/device-management/mqtt-contract.md) 与 [docs/hardware-simulation/README.md](../../docs/hardware-simulation/README.md)。


`sb-sim bridge` 串口源默认 `--idle-timeout 60`：超过 60 秒没有串口数据会主动下线；Wokwi VS Code 建议传 `--idle-timeout 15`，停模拟器后自动离线。
