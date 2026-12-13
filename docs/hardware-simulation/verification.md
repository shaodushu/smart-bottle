# 硬件模拟环境验收清单

> 状态标记：✅ 本机已实测；⚠️ 需人工；❌ 等真机/外设。
> **2026-12-12 起本机只跑真机**：后台只保留 `s3cam-posture-01`（「智能水杯真机」）；下面 §1.1 的 `sim dock/base` 命令仅作回归用，当前不要启动。真机 HX711/喝水联动见 §1.7 与 `real-hardware-guide.md`。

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
- [x] ✅ 设备详情/心跳历史可见水温、TDS、浊度、电量（legacy C3 profile）；重量/校准误差（基座）。

### 1.2 串口桥

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:samples/desk-dock-serial.jsonl \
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
- [x] ✅ 对 `wokwi-dock-01` 下发 1.4.0：部署 `failed`，任务 `error_code=ota_unsupported`（串口桥不实现 OTA，预期行为）。

### 1.4 后端与姿态测试

```bash
cd server && uv run ruff check app tests && uv run pytest -q
cd ../tools/posture_lab && .venv/bin/python -m pytest -q
```

- [x] ✅ 后端 48 passed（含 app API / 业务事件 / 提醒调度；2026-12-08 账号体系后）。
- [x] ✅ posture_lab 11 passed（需本地 venv；无摄像头也可跑单测）。

### 1.5 App 数据联通

```bash
./tools/hardware_lab/scripts/lab.sh sim dock --demo-events
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 \
  --email e2e-app@test.dev --password "$APP_PASSWORD" --email-code "$APP_EMAIL_CODE" \
  --admin-password "$ADMIN_PASSWORD" --timeout 90
```

- [x] ✅ `e2e_app.py` 本机 PASSED：设备上线 → 设置 → 测水质/坐姿 → 喝水/坐姿 → 提醒 → 管理端业务数据。
- [x] ✅ 云端公网 8080 + `ws://<PUBLIC_HOST>:8080/mqtt` 同样 PASSED。
- [x] ✅ App 用登录返回的每用户 MQTT 凭证（dynsec `%u`）只读 `smartbottle/v1/app/u/{user_id}/#`；设备 topic 不暴露给 App，跨账号订阅被 broker 拒绝。
- [x] ✅ iOS 模拟器真实模式：登录→绑定→首页/喝水/水质/坐姿/提醒页读取服务端数据并实时更新。

### 1.6 模拟器自测

```bash
cd tools/device_sim
uv run python -m unittest discover -s tests -v
```

- [x] ✅ 10 passed：双模型 profile、SBJSON 解析、telemetry 包装、posture_lab 事件转正式 posture 记录（含 `round_captured` 带 score 的新用例）。

### 1.7 真板摄像头坐姿链路（2026-12-11，`s3cam-posture-01`）

分工：OV2640 → HTTP MJPEG → Mac `posture_lab`（MediaPipe）→ `bridge --format posture-events` → 后端 `posture_records` → App。板子只出图，端侧 S3 推理未做。详见 [`real-hardware-guide.md`](real-hardware-guide.md) §5「摄像头 S3」。

```bash
# 1) 固件：tools/hardware_lab/firmware/camera-stream-s3
uvx --from platformio pio run -d tools/hardware_lab/firmware/camera-stream-s3 -e camera-stream-s3
# 2) 手动 BOOT+RST → 16MB 备份 → 单次 write-flash 四镜像（命令见 guide）
# 3) 取流
curl -s -o /tmp/s3cam.jpg "http://<ip>/jpg" && file /tmp/s3cam.jpg
# 4) Mac 推理（无人值守，每 20 s 一轮 5 帧）
cd tools/posture_lab && .venv/bin/python posture_lab.py --stream-url "http://<ip>/stream" \
  --no-window --max-seconds 1800 --auto-calibrate-seconds 5 --auto-rounds 20 \
  --subject S01 --distance 60 --lighting office
# 5) 转发
./tools/hardware_lab/scripts/lab.sh bridge --device-id s3cam-posture-01 --model desk-dock-s3 \
  --format posture-events --source file:../posture_lab/data/events/<session>.jsonl --follow \
  --presence --synthesize-hello --hold
```

- [x] ✅ 固件编译通过（RAM 12.5% / Flash 7.7%）；`esptool image-info` 确认 16 MB / DIO / 80 m 镜像头；`qio_opi` 变体被选中。
- [x] ✅ 无硬件端到端：假 MJPEG 服务器 → `posture_lab --stream-url --auto-rounds` 产出带 `score` 的 `round_captured`。
- [x] ✅ 真实 MQTT + 后端：合成 `round_captured`（upright 96 / slouch 58）经 `s3cam-posture-01` 入库 `posture_records`，设备 `online=1`，拿到绑定码。
- [x] ✅ 心跳线程：`--follow` 下 `last_seen_at` 持续刷新——最后一轮 posture 在 16:21:21，`last_seen_at` 到 16:23:47（146 s > 90 s 离线阈值）设备仍 `online=1`，`posture_records` 稳定为 2 行（没有新轮次，纯心跳续命）。
- [x] ✅ 真板烧录与出图（2026-12-11 实测）：`usb-reset` 可直接进 ROM（不再手动 BOOT）；四镜像一次写入 + `Hash of data verified`；串口 `psram: found=1 size=8388608` → `# cam init rc=0` → `sensor: pid=0x26` → `# wifi sta ip=192.168.2.174 rssi=-53` → `# http ready`。`curl /jpg` HTTP 200 / 7890 B / `JPEG 640x480`（PIL 可解码）；`curl /stream` 6 s 65 个 JPEG 分片；OpenCV 5 s 读 69 帧（≈14 fps）。`posture_lab --stream-url --max-seconds 30` 处理 349 帧、`rounds=0`（镜头对着天花板，无人体，符合预期）。
- [x] ✅ MAX98357A 测试音（2026-12-12 实测）：I2S BCLK=GPIO40 / LRC=GPIO41 / DIN=GPIO42，SD→3V3、Vin→5V；`curl /tone` 约 1.04 s 返回 `{"tone":1000,"ms":1000,"ok":true}`，4Ω3W 喇叭出声；同时 `curl /jpg` 200 / 640×480，摄像头不受影响。
- [x] ✅ 提醒播放闭环（2026-12-12 实测）：调度器 13:19 下发 posture `reminder/command` → bridge `--audio-url` → 真板 `/play` 出声 → 回 `spoken`；DB 同一 `request_id` 行 `sent`→`spoken`，App `/reminders` `today_count=1`、`next 13:49`。
- [x] ✅ TTS / 预置语音（2026-12-12 实测）：bridge `--tts`（Tingting，`bytes=73020`）与 `--audio-clip-dir`（16 kHz mono PCM WAV）都由 bridge 临时 HTTP 服务喂给真板 `/playurl`；`audio posture wav volume=60 -> {"ok":true}` → `reminder spoken`，DB id 67/68 均 `spoken`，播完 `/jpg` 仍 200。
- [x] ✅ 音频专用 81 口（2026-12-12 实测）：固件第二个 httpd 实例注册 `/tone`、`/play`、`/playurl`；`/stream` 保持连接时 `:81/play` 0.71 s 返回、`:81/playurl` 2.2 s 播完 2.28 s WAV，80 口 `/play` 同时超时（http=000）。
- [x] ✅ slouch 本地联动（2026-12-12 实测）：bridge `--slouch-remind` 收到合成 `kind=slouch` 后 `audio posture wav -> {"ok":true}` + `slouch -> spoken score=42`；随后真实摄像头轮次（round 2，score 67）在约 5 s 内触发 `slouch -> spoken score=67`（音量 100）。该播报不生成后端 `reminder_events`。
- [x] ✅ 扬声器出声客观校验（2026-12-12）：Mac 麦克风同时录音，1 kHz 测试音在 1 kHz 频带 max 比静音高 31 dB；`posture.wav` 播放段 RMS 比静音高约 25–30 dB。
- [x] ✅ HX711 读取+标定（2026-12-12）：DT=GPIO1 / SCK=GPIO2 / VCC=3V3；`/weight` 空载 raw≈417.8k、噪声约 ±40；200 g 砝码中位 raw=498119 → `scale=401.39 counts/g`，连续 5 次 199.9–200.0 g；卸载后零漂约 -3 g，空载重新 `?tare=1` 后 -0.1~+0.1 g；`/stream` 占用时 `:81/weight` 仍可读。
- [x] ✅ HX711 掉电唤醒修复（2026-12-13）：PD_SCK 被高电平保持 >60 µs 会进掉电态，回低后首次转换约 400 ms；旧逻辑每次 `/weight` 上拉探 SCK 再立即查 DOUT，等于每秒重新掉电。改为首次拉低 SCK 并保持、轮询 DOUT 最多 500 ms。复位日志 `# hx711 ready dt=1 sck=2 scale=401.3900 offset=416004`；空载 `/weight` 连续 5 次 `ready:true raw≈415.6k weight≈-1.0 g`；bridge 恢复 `weight 0 g`，后端心跳 `weight_g=0`，App 设备页「台面重量 0 g / 剩余 0 ml / 容量 500 ml」。
- [x] ✅ 称重→后台/App（2026-12-12）：`bridge --weight-url http://192.168.2.174:81 --weight-interval 2 --heartbeat-interval 5 --presence --hold` 后，后端 `devices.weight_g=0`、`device_heartbeats` 每 5 s 一行（0–1 g）；App 进程内 `Device.weightG=0`。**放 50 g 砝码后板子读 51.0–51.2 g，后端心跳与 App 在 5 s 内均变 51**；单点 200 g 标定在 50 g 偏高约 1.1 g，双点标定待做。2026-12-12 当时桥带 `--no-water`，水质字段为 `null`、App 显示「水质未测」；**2026-12-13 起加 `--tds-url` 并去掉 `--no-water`，见下一条。**
- [x] ✅ 只保留真机（2026-12-12）：删除 `sim-dock-01` / `sim-base-01` / `e2e-app-01` / `e2e-run-01` / `wokwi-dock-01` 五台模拟设备（连带 60,118 条心跳、10,028 条喝水、1,786 条水质等记录）；后台 `devices` 仅 `s3cam-posture-01`（显示名「智能水杯真机」，绑定 `posture-demo`），清空 32 条假 `water_readings`、458 条心跳里的水质字段和旧 retained app state；App 截图确认设备名、在线状态和「水质未测」。实发 MQTT `command.measure_water` → bridge 回 `ok:false / water_sensor_unavailable`，`water_readings` 仍为 0。
- [x] ✅ 喝水状态机单测（2026-12-12）：`cd tools/device_sim && PYTHONPATH=. uv run python -m unittest discover -s tests -q` → **47 tests OK（含 7 个 TDS bridge 测试）**；覆盖端起/放回少 20 g → `drank 20 ml`、轻瓶 81.8→61.8 g（默认阈值 10 g）、显式阈值 80 g 下 50 g 忽略、端起没喝不记、变重 `refill`、3 s 稳定要求、一次放回只发一个事件、离开 20 min → `away`、`--no-water` 心跳无水字段、`calibration-error-g` 覆盖、`measure_water` 被拒绝；**默认要求真实端起/放回，逐步拿掉砝码 202→101→50→29→0 g 不产生事件；`--drink-on-scale` 模式改为纯稳定差值，可低于 10 g、可从 0 g 起步，59.5→8.8 g 会记 `drank`**。
- [x] ✅ 真机物理喝水事件（2026-12-12 复测）：默认阈值 10 g 下，bridge 日志先出现两次 `drink refill 20 ml`（加水，61.8→81→101.7 g），随后 `drink drank 20 ml`；`drank` 今日合计 1 次 / 20 ml；App 首页截图确认「今天喝水 1 次 / 20 ml / 完成 13%」。首次 81.8→61.8 g 因旧默认阈值 80 g 漏记，已修复并加轻瓶回归测试。
- [x] ✅ 砝码误判清理（2026-12-12，历史）：复测后分次拿走秤上的标定砝码/重物（202→101→50→29→0 g，约 40 s），旧“秤上直接减少也记”逻辑把每次稳定下降当成喝水/补水，产生 4–10 号共 7 条假事件。当时改为默认只认端起/放回并清理。**该策略随后按产品规则再次调整，见下一条。**
- [x] ✅ 秤上直接喝/倒模式（2026-12-12 23:28 起）：用户确认实际用法是“不端起，直接在秤上喝/倒”，因此真机 bridge 固定 `--drink-on-scale`。该模式改为纯稳定差值：减少 ≥15 g 记 `drank`，增加 ≥15 g 记 `refill`，**不套用 10 g 端起阈值，重量可降到 10 g 以下或 0**。实测 79.9→59.5 g 记 `drank 20 ml`；59.5→8.8 g（50.7 g）因仍走旧阈值被误判为 `lifted`，修复后按实测补记 **50 ml**（`drink_events` id 5），App 为 **3 次 / 90 ml**。23:36 空载 8.5 g 执行 `?tare=1`（offset 416004）后秤重归零，按产品容量 **500 ml** 计算剩余：剩余 = 当前秤重（1 g≈1 ml），App 首页/设备页新增“剩余 / 容量”（容量暂为 App `Device` 模型常量 500 ml，未做服务端配置）。`--drink-on-scale` 下加减砝码同样按水记账，符合当前测试规则。
- [ ] ⚠️ 真机坐姿准确率未验证：摄像头需拍到完整上半身；`round_captured.pred` 随姿势变化（坐直 upright / 塌肩 slouch）还没在真板上观察到。首帧可能偏黑（曝光未收敛），等 5 s。

## 2. Wokwi 网页验收（P1）

### 2.1 桌面基座

1. 打开 [Wokwi S3 项目](https://wokwi.com/projects/482635302091211777)，或导入 `firmware/desk-dock-s3/diagram.json` + `sketch.ino`；Library Manager 安装 `libraries.txt` 依赖。
2. 编译运行；Serial Monitor 115200。
3. 拖动 DS18B20/电位器/超声距离；HX711 用 Automation 场景设 load（或代码写死重量）。

- [ ] ⚠️ 串口出现 `SBJSON:{"type":"hello"...}`、telemetry/heartbeat。
- [ ] ⚠️ 电位器/温度/重量变化反映到 telemetry。
- [ ] ⚠️ 保存串口日志 → `lab.sh bridge --source file:...`；后端/App 出现 `wokwi-dock-01`。
- [ ] ⚠️ Wokwi 网页不能直连本机 MQTT；记录这是串口日志回放，不是实时设备。
- [ ] ⚠️ 不用 Wokwi CLI/CI（配额/token 不纳入）。

### 2.1.1 VS Code / CLI 实时链路

- [x] ✅ `wokwi_vscode/wokwi.toml` 含 `rfc2217ServerPort = 4000`；`wokwi-cli lint` 仅 2 个 unsupported-part info。
- [x] ✅ `wokwi_vscode/build.sh` PlatformIO 编译成功（无 `secrets.h`：RAM 7.6% / Flash 11.0%；有 `secrets.h` 直连版：RAM 15.4% / Flash 33.6%，均 SUCCESS）。
- [x] ✅ 固件直连链路（不经过模拟器）：用 device 凭证 + `ws://175.24.165.179:8080/mqtt`（paho 等价报文）发布 hello/status/heartbeat → 云端 `devices.wokwi-dock-01` 落库 `fw_version=0.2.0 / rssi_dbm=-58 / ssid=Wokwi-GUEST / ip=10.13.37.2`；订阅 `ota/command` + `command` SUBACK 均为 granted。
- [ ] ⚠️ Wokwi for VS Code：Start Simulator，串口应出现 `# wifi Wokwi-GUEST …`、`# direct MQTT connected`，后台/App 直接看到 `wokwi-dock-01` 实时在线（不再需要 bridge）。
- [ ] ⚠️ CLI 兜底：`WOKWI_CLI_TOKEN` + `run_cli.sh`；免费 5 分钟/月度配额，不能长期挂。当前 `~/.wokwi/user.tok` 是 VS Code license 而非 CI token，CLI 报 `API Error: Unauthorized`。
- [x] ✅ `sources.py` 用 pyserial `serial_for_url`，支持 `rfc2217://` 和普通 `/dev`。

### 2.2 真实 S3 接线/上板

- [x] ✅ 真实两块 S3：[`real-dock-s3-wiring.svg`](real-dock-s3-wiring.svg)、[`real-base-s3-wiring.svg`](real-base-s3-wiring.svg) / HTML 可打开；TBD 项明确。
- [x] ✅ 单一事实源：[`hardware-connection-manifest.yaml`](hardware-connection-manifest.yaml)；指南：[`real-hardware-guide.md`](real-hardware-guide.md)。
- [x] ✅ `firmware/bottle-base-s3` 已用 PlatformIO 编译成功（ESP32-S3，ADS1X15 2.6.2）。
- [ ] ⚠️ 真实上板按 guide 做 I2C 扫描/传感器/标定/App 验收；当前未上板。
- [ ] ⚠️ C3 仅 legacy，不作为真实路径。

## 3. 实物面包板（P2，等硬件）

按 `docs/obsidian/面包板验证方案.md` 接线，逐项打勾：

- [ ] ❌ 供电：Type-C 插电脑 USB；面包板已就位；板子 5V 脚 → 面包板 5V 轨；MB-102 未接；5V3A 充电头未同时插入。
- [ ] ❌ 断电通断：GND 全通；5 V 未串到 3V3/GPIO。
- [x] ✅ 上电 I2C 扫描（2026-12-13）：`camera-stream-s3` 用 I2C SDA=GPIO21 / SCL=GPIO38，启动串口打印 `# i2c device 0x48`（ADS1115）；OLED `0x3C` 当前阶段不接，扫不到属正常。
- [ ] ❌ 本期不接项：DS18B20（当前板走 TDS 模块 T1，悬空）、浊度 SEN0189（AIN2）、超声 JSN-SR04T（GPIO9/10）均未接线；1413 µS/cm 标液未采购。
- [ ] ❌ 蜂鸣器：GPIO12 经 1 kΩ + NPN 驱动，鸣叫可控（器件已有）。
- [x] ✅ ADS1115/TDS 原始值（2026-12-13）：TDS Board V1.0 的 `A/AOUT` 直连 AIN1，`+`→5V、`-`→GND、`T1` 悬空；`/tds` 清水 `raw=2512/mv=314.00`（连续 5 次一致），同一杯水加盐后 `raw=19200/mv=2400.00`（2 次 2398–2400），前端响应正常；盐水超过模块 0–2.3V 标称上限，只做响应验证。ppm 换算、1413 µS/cm 标定与温补仍未做。
- [x] ✅ TDS→bridge→后端/App（2026-12-13）：bridge 新增 `--tds-url http://192.168.2.174:81 --tds-interval 5`，按 DFRobot 曲线（25°C 参考，未标定）把 `mv` 换算为 `tds_ppm`；实测 `2400 mV → 668 ppm`，后端 `devices.tds_ppm=668`、`water_readings` id 1（`source=heartbeat`）与 id 2（MQTT `measure_water`，`source=measure`）均为 668 ppm；heartbeat 只带 `tds_ppm`，不带模拟水温/浊度/电量；App 首页显示「水质 668 ppm / 偏高」。`--tds-url` 与 `--no-water` 互斥，接 TDS 后已去掉 `--no-water`。
- [ ] ❌ 称重：HX711 去皮 + 200 g 砝码或已知重物线性与回零。（摄像头板 `camera-stream-s3` 已用 GPIO1/2 + `/weight` 实测读取、去皮与 200 g 单点标定，2026-12-12：`scale=401.39`，读数 199.9–200.0 g；卸载零漂约 -3 g，空载重新去皮后 -0.1~+0.1 g；100g/500g 多点线性待补）
- [x] ✅ 喝水联动：真机不端起、直接在秤上喝/倒（`--drink-on-scale`），稳定减少 ≥15 g 记 `drank`，增加 ≥15 g 记 `refill`；2026-12-12 实测 20 ml + 50 ml 落库，App 3 次/90 ml；空载去皮后剩余=秤重，容量 500 ml。
- [ ] ❌ Wi-Fi/MQTT：设备在管理后台上线；心跳/重量正确。
- [ ] ❌ 摄像头：Mac 摄像头或真板 `camera-stream-s3` 的 `/stream` → `posture_lab` MediaPipe；先跑 10 人误报 ≤1 次/小时。真板烧录与出图未验证（固件已编译、无硬件链路已跑通，见 §1.7）。
- [ ] ❌ 固件 OTA：真实 flash 写入/回滚（本期未实现，仅 sb-sim 验证后端状态机）。

## 4. 明确未验证项

| 项 | 原因 |
| --- | --- |
| OV2640 成像 / FPC 接口 | Wokwi 不支持；真板固件已编译，未烧录验证 |
| ADS1115 时序/量程 | Wokwi 无官方 part；等真板 |
| TDS 原始值趋势、称重线性、长期漂移 | 2026-12-13 已通清水/盐水 → bridge → 后端/App；绝对值标定需标液与温补（后续） |
| HX711 机械结构/回零 | 需真实支架与砝码 |
| BLE 瓶底→基座 | 仓库无 BLE 桥接固件 |
| Wi-Fi RF/天线/功耗 | Wokwi/串口桥不覆盖 |
| 无线充 TX/RX、IP5306 | Wokwi 不支持；需硬件 |
| 自定义录音 / TTS / 音频下发 | TTS 与预置 WAV 已能经真板 `/playurl` 播放（2026-12-12）；App 录音上传 / 后端音频文件下发未做 |
| 真实 OTA flash/回滚 | 本期固件未实现 OTA |
| 立板摄像头几何/端侧 S3 推理 | 需产品机位与固件 |

## 5. 常见故障

| 现象 | 处理 |
| --- | --- |
| `docker compose` 拉 `nginx:alpine` 超时 | 本机 Docker Hub 不可达；`lab.sh` 已固定 `docker.m.daocloud.io` 镜像 |
| 端口 8080/1883/3000 被占 | `lsof -nP -iTCP:<port>` 查占用；停旧服务或临时改端口 |
| host 跑 E2E 连不上 broker | 必须 `MQTT_HOST=127.0.0.1`；`lab.sh e2e` 已处理 |
| bridge 设备刚上线又离线 | 同一 `device_id` 有两个进程（client_id 冲突）；一台设备只留一个进程 |
| Wokwi 网页不能访问本机 MQTT | 保存串口日志后用 `lab.sh bridge` 回放；或用 VS Code + `secrets.h` 直连云（方案 B） |
| Wokwi 串口没有 `SBJSON` | 波特率 115200；库是否安装；是否用对 sketch/diagram |
| 固件串口没有 `SBJSON` | 串口波特率 115200；库未安装 |
| 直连版串口无 `# direct MQTT connected` | 检查 `secrets.h` 的 `MQTT_URI`（`ws://…:8080/mqtt`）、`DEVICE_ID==client_id`、device 密码；Wi-Fi 需 `Wokwi-GUEST`/信道 6 |
| WS 握手 502 | 网关要求 `Sec-WebSocket-Protocol: mqtt`；esp-mqtt 默认带，手写客户端要显式加 |
| OTA 任务一直 pending | 设备 ID 与固件 model 不匹配；或设备不在线；看后端日志 |
