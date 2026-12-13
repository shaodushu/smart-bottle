# 硬件模拟环境验收清单

> **归档快照（2026-12-06），可能已过时。** 以 [`docs/hardware-simulation/verification.md`](../../hardware-simulation/verification.md) 为准（含方案 B 直连、App 数据联通、部署/OTA 回归）。

> 状态标记：✅ 本机已实测；⚠️ 需人工；❌ 等真机/外设。

## 1. 本机自动化（P0）

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh up
curl -fsS http://127.0.0.1:8080/healthz
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}' | grep sb-
```

- [x] ✅ `sb-mosquitto/sb-backend/sb-admin/sb-gateway` healthy。
- [x] ✅ 8080/1883 只监听 `127.0.0.1`（`deploy/compose.lab.yaml`）。
- [x] ✅ `/healthz` 返回 ok。

### 1.1 双型号云端假设备

```bash
./tools/hardware_lab/scripts/lab.sh sim dock   # 终端 1
./tools/hardware_lab/scripts/lab.sh sim base   # 终端 2
./tools/hardware_lab/scripts/lab.sh status
```

- [x] ✅ `sim-dock-01` 在线，heartbeat 含 `weight_g/calibration_error_g`。
- [x] ✅ `sim-base-01` 在线，heartbeat 含 `water_temp_c/tds_ppm/turbidity_ntu/battery_pct`。
- [x] ✅ 后端 `devices` 表：`sim-dock-01 → esp32s3 / 412 g`，`sim-base-01 → esp32c3 / weight NULL`。
- [x] ✅ 设备详情/心跳历史可见水温、TDS、浊度、电量（C3）；重量/校准误差（基座）。

### 1.2 串口桥

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:samples/wokwi-dock-serial.jsonl \
  --replay-delay-ms 200 --hold \
  --jsonl ../hardware_lab/data/wokwi-dock.jsonl
```

- [x] ✅ MQTT 出现 `wokwi-dock-01`，`chip=esp32s3`，`weight_g=398`。
- [x] ✅ `lab/telemetry` 消息落到 JSONL；后端不订阅、不建设备行之外的业务表。
- [x] ✅ 收到 `ota/command` 时默认回报 `failed/ota_unsupported`（不会挂 30 分钟）。
- [x] ✅ 设备详情显示「设备信息与硬件状态」：水温/TDS（好中差标签）/浊度/电量/距离/重量/校准误差；下方有 TDS/浊度趋势图；心跳表含水质列。

### 1.3 OTA 回归

```bash
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-dock-01 --full
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-base-01 --model bottle-base-c3 --full
```

- [x] ✅ 两次 `E2E PASSED`：在线升级、离线补发、SHA-256 失败、重试成功。
- [x] ✅ 对 `wokwi-dock-01` / `wokwi-base-01` 下发 1.4.0：部署 `failed`，任务 `error_code=ota_unsupported`（串口桥不实现 OTA，预期行为）。

### 1.4 后端与姿态测试

```bash
cd server && uv run ruff check app tests && uv run pytest -q
cd ../tools/posture_lab && .venv/bin/python -m pytest -q
```

- [x] ✅ 后端 14 passed。
- [x] ✅ posture_lab 11 passed（需本地 venv；无摄像头也可跑单测）。

### 1.5 模拟器自测

```bash
cd tools/device_sim
uv run python -m unittest discover -s tests -v
```

- [x] ✅ 10 passed：双模型 profile、SBJSON 解析、telemetry 包装、posture 事件过滤（含 `round_captured` 带 score）。

## 2. Wokwi 人工验收（P1）

### 2.1 桌面基座

- [ ] ⚠️ 新建 ESP32-S3 DevKitC-1 项目，导入 `firmware/desk-dock-s3/diagram.json` + `sketch.ino`。
- [ ] ⚠️ Library Manager 安装 `Adafruit GFX Library`、`Adafruit SSD1306`、`HX711`、`OneWire`、`DallasTemperature`。
- [ ] ⚠️ 编译成功，串口 115200 出现 `SBJSON:{"type":"hello"...}`。
- [ ] ⚠️ 拖动 DS18B20 温度、两个电位器、HC-SR04 距离 → `water_temp_c/tds_ppm/turbidity_ntu/distance_cm` 变化；HX711 用 Wokwi Automation 设置 `load` → `weight_g` 变化。
- [ ] ⚠️ OLED 显示重量/TDS/NTU/温度/距离。
- [ ] ⚠️ 保存串口日志 → `lab.sh bridge --source file:...` → 管理后台出现设备。

### 2.2 检测底座

- [ ] ⚠️ 新建 ESP32-C3-DevKitM-1 项目，导入 `firmware/bottle-base-c3/diagram.json` + `sketch.ino`。
- [ ] ⚠️ 安装 `OneWire`、`DallasTemperature`，编译运行。
- [ ] ⚠️ 串口出现 hello/telemetry/heartbeat；电位器/温度变化反映到 `tds_ppm/turbidity_ntu/water_temp_c`。
- [ ] ⚠️ 串口日志经 bridge 后，管理后台显示 `bottle-base-c3`，且 `weight_g` 为空。
- [ ] ⚠️ 明确记录：此链路绕过 BLE，只验证设备管理与遥测，不验证瓶底→基座 BLE。

## 3. 实物面包板（P2，等硬件）

按 `docs/obsidian/面包板验证方案.md` 接线，逐项打勾：

- [ ] ❌ 供电：Type-C 插电脑 USB；板子 5V 脚 → 面包板 5V 轨；MB-102 未接；5V3A 充电头未同时插入。
- [ ] ❌ 断电通断：GND 全通；5 V 未串到 3V3/GPIO。
- [x] ✅ 2026-12-13 上电 I2C 扫描：`camera-stream-s3` 用 SDA=GPIO21 / SCL=GPIO38，启动串口打印 `# i2c device 0x48`（ADS1115）；OLED `0x3C` 当前阶段不接，扫不到属正常。
- [ ] ❌ 本期不接项：DS18B20（当前板走 TDS 模块 T1，悬空）、浊度 SEN0189（AIN2）、超声 JSN-SR04T（GPIO9/10）均未接线；1413 µS/cm 标液未采购。
- [ ] ❌ 蜂鸣器：GPIO12 经 1 kΩ + NPN 驱动，鸣叫可控（器件已有）。
- [x] ✅ 2026-12-13 ADS1115/TDS 原始值：TDS Board V1.0 `A/AOUT`→AIN1、`+`→5V、`-`→GND、`T1` 悬空；`/tds` 清水 `raw=2512/mv=314.00`（连续 5 次一致），同一杯水加盐后 `raw=19200/mv=2400.00`（2 次 2398–2400），前端响应正常；盐水超过模块 0–2.3V 标称上限，只做响应验证。ppm 换算、标定与温补仍未做。
- [x] ✅ 2026-12-13 TDS→bridge→后端/App：`--tds-url http://192.168.2.174:81 --tds-interval 5`，按 DFRobot 曲线（25°C 参考，未标定）换算；`2400 mV → 668 ppm`，后端 `devices.tds_ppm=668`、`water_readings` 两条（heartbeat/measure）均 668 ppm；heartbeat 只带 `tds_ppm`，App 首页显示「水质 668 ppm / 偏高」。`--tds-url` 与 `--no-water` 互斥，已去掉 `--no-water`。
- [ ] ❌ 称重：HX711 去皮 + 200 g 砝码或已知重物线性与回零。
- [ ] ❌ Wi-Fi/MQTT：设备在管理后台上线；心跳/重量正确。
- [ ] ❌ 摄像头：Mac `posture_lab` 先跑 10 人误报 ≤1 次/小时；S3-CAM OV2640 MJPEG 到 App 留到真机。
- [x] ✅ 2026-12-11 真板链路（无硬件复测）：`firmware/camera-stream-s3` 编译通过（RAM 12.5%/Flash 7.7%，16MB/DIO 镜像头）；假 MJPEG 服务器 → `posture_lab --stream-url --auto-rounds` 产出带 `score` 的 `round_captured`；合成事件经 `s3cam-posture-01` 入库 `posture_records`（upright 96 / slouch 58），设备 `online=1`，心跳线程在 `--follow` 下持续刷新 `last_seen_at`（停 100 s 仍在线）。
- [x] ✅ 2026-12-11 真板烧录与出图（实测）：`usb-reset` 直接进 ROM，四镜像单次写入并校验；串口 `psram: found=1 size=8388608` → `# cam init rc=0` → `sensor: pid=0x26` → `# wifi sta ip=192.168.2.174 rssi=-53` → `# http ready`。`curl /jpg` 200 / 7890 B / 640×480；`/stream` OpenCV 5 s 读 69 帧（≈14 fps）；`posture_lab --stream-url` 跑 30 s 处理 349 帧（镜头对天花板，rounds=0）。**坐姿准确率仍未验**。
- [x] ✅ 2026-12-12 MAX98357A 测试音：I2S BCLK=GPIO40 / LRC=GPIO41 / DIN=GPIO42，SD→3V3、Vin→5V；`curl /tone` 返回 `{"ok":true}` 且喇叭出声；`/jpg` 同时正常。
- [x] ✅ 2026-12-12 提醒播放闭环：调度器 `reminder/command` → bridge `--audio-url` → 真板 `/play` 出声 → `reminder spoken`；DB 同一 `request_id` 由 `sent` 更新为 `spoken`，App 今日提醒计数 +1。
- [x] ✅ 2026-12-12 TTS / 预置语音：bridge `--tts`（Tingting）或 `--audio-clip-dir` → 临时 HTTP 服务 → 真板 `/playurl` 流式播放 WAV（`{"ok":true}`）→ `reminder spoken`；DB id 67/68 均 `spoken`，播完 `/jpg` 仍 200。
- [x] ✅ 2026-12-12 音频 81 口 + slouch 联动：`/stream` 保持连接时 `:81/play` 0.71 s、`:81/playurl` 2.2 s 播完 2.28 s WAV（80 口同时超时）；bridge `--slouch-remind` 对合成 slouch 与真实摄像头轮次（score 67）都触发 `slouch -> spoken`。Mac 麦克风校验：测试音频带高 31 dB、语音 RMS 高 25–30 dB。该播报不写后端 `reminder_events`。
- [x] ✅ 2026-12-12 HX711 读取+标定：DT=GPIO1 / SCK=GPIO2 / VCC=3V3，`/weight` 返回 `ready:true`、空载 raw≈417.8k（噪声约 ±40）；同一秒连发三次均 ready；`/stream` 占用时 `:81/weight` 仍可读；`/jpg` 640×480、`/play` 正常。**200 g 砝码：中位 raw=498119 → `scale=401.39 counts/g`，连续 5 次 199.9–200.0 g**。**卸载后零漂约 -3 g，空载重新 `?tare=1`（offset 417841→416628）后读数 -0.1~+0.1 g**；100g/500g 多点线性待补。
- [x] ✅ 2026-12-13 HX711 掉电唤醒修复：PD_SCK 高电平 >60 µs 进掉电，回低后首次转换约 400 ms；旧固件每次 `/weight` 上拉探 SCK 再立即查 DOUT，等于每秒重新掉电。改为首次拉低 SCK 并保持、轮询 DOUT 最多 500 ms。复位日志 `# hx711 ready dt=1 sck=2 scale=401.3900 offset=416004`；空载连续 5 次 `ready:true raw≈415.6k weight≈-1.0 g`；bridge 恢复 `weight 0 g`，后端心跳 `weight_g=0`，App「台面重量 0 g / 剩余 0 ml」。
- [x] ✅ 2026-12-12 称重→后台/App：`bridge --weight-url http://192.168.2.174:81 --weight-interval 2 --heartbeat-interval 5 --presence --hold` 后，后端 `devices.weight_g=0`、`device_heartbeats` 每 5 s 一行；App 进程内 `Device.weightG=0`。**放 50 g 砝码后板子读 51.0–51.2 g，后端心跳与 App 均变 51（5 s 内）**；单点 200 g 标定低载偏高约 1.1 g，双点待做。bridge 同 device_id 只能跑一条。2026-12-12 当时桥带 `--no-water`，App 显示「水质未测」；**2026-12-13 起加 `--tds-url` 并去掉 `--no-water`**。
- [x] ✅ 2026-12-12 只保留真机：删除 `sim-dock-01`/`sim-base-01`/`e2e-app-01`/`e2e-run-01`/`wokwi-dock-01`，后台只剩 `s3cam-posture-01`（名「智能水杯真机」）；清空 32 条假水质、458 条心跳水质字段与旧 retained app state；App 确认在线/真机名/水质未测。实发 `measure_water` → bridge 回 `water_sensor_unavailable`，`water_readings` 仍 0。
- [x] ✅ 2026-12-12 喝水检测单测：47 tests OK（含 7 个 TDS bridge 测试），覆盖端起/放回 `drank 20 ml`、轻瓶 81.8→61.8 g（默认阈值 10 g）、显式 80 g 阈值下 50 g 忽略、端起没喝、`refill`、3 s 稳定、一次返回一个事件、20 min `away`、`--no-water`、`calibration-error-g`、`measure_water` 拒绝；**默认要求真实端起/放回，逐步拿走砝码 202→101→50→29→0 g 不产生事件；`--drink-on-scale` 改为纯稳定差值，59.5→8.8 g 会记 `drank`，可从 0 g 起步**。
- [x] ✅ 2026-12-12 真机物理喝水事件复测：默认阈值 10 g 下，bridge 先记两次 `refill 20 ml`（加水 61.8→81→101.7 g），再记 `drank 20 ml`；今日 `drank` 合计 1 次/20 ml，App 首页显示「今天喝水 1 次 / 20 ml / 完成 13%」。首次 81.8→61.8 g 因旧阈值 80 g 漏记，已修复并加回归测试。
- [x] ✅ 2026-12-12 砝码误判清理（历史）：复测后分次拿走标定砝码（202→101→50→29→0 g），旧“秤上直接减少也记”逻辑产生 4–10 号共 7 条假事件。当时已改为默认只认端起/放回；**该策略随后按产品规则再次调整**。
- [x] ✅ 2026-12-12 秤上直接喝/倒模式：用户确认实际用法是不端起、直接在秤上喝/倒，真机 bridge 固定 `--drink-on-scale`。改为纯稳定差值：减少 ≥15 g 记 `drank`、增加 ≥15 g 记 `refill`，不套用 10 g 端起阈值。79.9→59.5 g 记 `drank 20 ml`；59.5→8.8 g 因旧阈值漏记，修复后按实测补记 **50 ml**（id 5），App **3 次/90 ml**。23:36 空载 8.5 g 去皮为 0（offset 416004），容量 **500 ml**，剩余=当前秤重；App 首页/设备页显示“剩余 / 容量”。
- [ ] ❌ 固件 OTA：真实 flash 写入/回滚（本期未实现，仅 sb-sim 验证后端状态机）。

## 4. 明确未验证项

| 项 | 原因 |
| --- | --- |
| OV2640 成像 / FPC 接口 | Wokwi 不支持；真板已出图（`/jpg` 640×480、`/stream` ~14 fps），坐姿准确率未验 |
| ADS1115 时序/量程 | Wokwi 无官方件；等真板 |
| TDS 原始值趋势、称重线性、长期漂移 | 2026-12-13 已通清水/盐水 → bridge → 后端/App；绝对值标定需标液与温补（后续） |
| HX711 机械结构/回零 | 需真实支架与砝码 |
| BLE 瓶底→基座 | 仓库无 BLE 桥接固件 |
| Wi-Fi RF/天线/功耗 | Wokwi/串口桥不覆盖 |
| 无线充 TX/RX、IP5306 | 需硬件 |
| 自定义录音 / TTS / 音频下发 | TTS 与预置 WAV 已能经真板 `/playurl` 播放（2026-12-12）；App 录音上传 / 后端音频文件下发未做 |
| 真实 OTA flash/回滚 | 本期固件未实现 OTA |
| App ↔ 后端 ↔ 设备 | App 仍 Mock；服务端无 App 业务 API |
| 立板摄像头几何/端侧 S3 推理 | 需产品机位与固件 |

## 5. 常见故障

| 现象 | 处理 |
| --- | --- |
| `docker compose` 拉 `nginx:alpine` 超时 | 本机 Docker Hub 不可达；`lab.sh` 已固定 `docker.m.daocloud.io` 镜像 |
| 端口 8080/1883/3000 被占 | `lsof -nP -iTCP:<port>` 查占用；停旧服务或临时改端口 |
| host 跑 E2E 连不上 broker | 必须 `MQTT_HOST=127.0.0.1`；`lab.sh e2e` 已处理 |
| bridge 设备刚上线又离线 | 同一 `device_id` 有两个进程（client_id 冲突）；一台设备只留一个进程 |
| Wokwi 连不上本机 broker | 免费版不能访问局域网；用串口桥，或付费私有网关 |
| 固件串口没有 `SBJSON` | 串口波特率 115200；库未安装；`USE_WIFI_MQTT=1` 但缺 `secrets.h` |
| OTA 任务一直 pending | 设备 ID 与固件 model 不匹配；或设备不在线；看后端日志 |
