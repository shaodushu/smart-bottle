---
name: hardware-lab
description: 智能水杯硬件模拟实验台：启动本机 Compose、双型号 sb-sim、Wokwi 网页固件仿真、设备水质/电量/趋势展示、OTA 拒绝演示与验收排障。
---

# 硬件模拟实验台（smart-bottle）

没有真机时，用本机 MQTT + 双型号模拟器 + Wokwi 网页/串口桥验证设备在线、心跳、水质、OTA 与后台展示。

## 当前真机（2026-12-15）

真机在 `192.168.2.174`（ESP32-S3-CAM + OV2640 + HX711 + TDS/ADS1115 + MAX98357A），当前激活/配网为 `bottle-0001`（`smart-bottle-s3`），固件 **1.0.5** 直连 MQTT，**不需要 bridge**：自己上报 hello/status/heartbeat（含 weight_g/tds_ppm），订阅 `command`/`reminder/command`/`settings`/`ota/command`，响应 `posture_check`（抓帧 POST Mac `:8090/infer`，上传快照 `/api/v1/app/posture/snapshot`，回 `command/result`）、`measure_water`（读 TDS 回 ppm）、`tare_weight`（当前 raw 写 offset）、`calibrate_weight`（`known_g` → `(raw-offset)/known_g` 写 scale；空托盘/异常读数拒绝为 `scale_invalid_weight`），收到 `reminder/command` 播 `audio_url` WAV 并回 `reminder` ack；`ota/command` 仅记日志。**1.0.4 起每 1 s 用 HX711 做秤上喝水判定**：稳定 ±5 g/3 s 后，降 ≥15 g 发 `drink drank`、升 ≥15 g 发 `drink refill`（1 g≈1 ml），并在发 drink 前补发 heartbeat 更新 App 台面重量/今日喝水；`/weight?tare=1`、`?scale=`、`?offset=` 后重建基线。**1.0.5 起 App 设备页「空杯归零 / 砝码校准」走 `POST /api/v1/app/weight/tare` `/weight/calibrate` → MQTT 命令 → 固件写 NVS `hx711` 并回结果；`/weight?offset=<raw>` 可恢复 offset。**`posture_check` 前先起 `tools/posture_lab/.venv/bin/python tools/posture_lab/posture_service.py --port 8090`。启动顺序：`lab.sh up` → 起 posture_service → `start-app`。旧 `s3cam-posture-01` + `sb-sim bridge` 只适用 1.0.2 之前固件或 bridge 喝水检测；下面「快速开始」里的 `sim dock/base` 只在没有真机时用；当前后台只保留真机，不要再启动模拟设备。

## 快速开始

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh up          # Compose，只绑 127.0.0.1
./tools/hardware_lab/scripts/lab.sh sim dock --demo-events   # sim-dock-01，含喝水/坐姿事件与命令响应
./tools/hardware_lab/scripts/lab.sh sim base    # legacy C3 profile；真实瓶底用 bottle-base-s3
./tools/hardware_lab/scripts/lab.sh status
```

App 只连真实服务：邮箱+密码登录（首次注册需要邮箱验证码；未配 SMTP 时验证码写后端日志）。REST 走 `/api/v1/app`，MQTT 用登录返回的每用户凭证，只订阅 `smartbottle/v1/app/u/{user_id}/{device_id}/state`；绑定设备需要管理端「设备详情」里的绑定码。登出会清空本地 auth/device/settings/voices，重登不恢复绑定。完整契约见 `docs/device-management/app-api.md` 与 [accounts.md](../../../docs/device-management/accounts.md)。启动模拟器与 App 的完整步骤见 `start-app` 技能。

管理后台：<http://127.0.0.1:8080>；健康检查：`/healthz`。

## 四层替身

| 层级 | 入口 | 说明 |
| --- | --- | --- |
| 云端 MQTT 假设备 | `lab.sh sim dock\|base` | `tools/device_sim`，在线/心跳/OTA，水质字段随 heartbeat 入库 |
| 固件/GPIO | Wokwi 网页 / VS Code | S3 `diagram.json` + `sketch.ino`；串口日志经 `sb-sim bridge`；有 `secrets.h` 时固件直连云 MQTT |
| 实物面包板 | 同上一份 sketch | 按 `docs/hardware-simulation/wiring.md` 接线；真板 `USE_ADS1115=1` |
| Mac 摄像头姿态 | `tools/posture_lab` | MediaPipe；`lab.sh posture` 跑 11 项测试 |
| 真板 OV2640 出图 | `firmware/smart-bottle-s3` → `posture_lab --stream-url` | 板子只出 Wi-Fi MJPEG，识别仍在 Mac |

## 真板摄像头坐姿链路（ESP32-S3-N16R8-CAM）

板子：OV2640（FPC 已插），16 MB flash / 8 MB PSRAM，uid `68ee8f4d5210`。**摄像头独占 GPIO4–18**（XCLK 15、SIOD 4、SIOC 5、VSYNC 6、HREF 7、PCLK 13、D0–D7=11/9/8/10/12/18/17/16，PWDN/RESET=-1），与 dock 外设二选一。

```bash
# 1) 固件（本机无 pio）
uvx --from platformio pio run -d tools/hardware_lab/firmware/smart-bottle-s3 -e smart-bottle-s3
# 2) 首次手动 BOOT+RST（之后 --before usb-reset 自动进 ROM）→ flash-id 必须 16MB →
#    16MB read-flash 备份 → 单次 write-flash 四镜像，--after watchdog-reset 才会真正重启进 app
#    （完整命令见 start-hardware 技能 §0.5 和 tools/hardware_lab/firmware/smart-bottle-s3/README.md）
# 3) 出图
curl -s -o /tmp/s3cam.jpg "http://<ip>/jpg" && file /tmp/s3cam.jpg   # 640x480 JPEG
# 4) Mac 推理（无人值守）
cd tools/posture_lab && .venv/bin/python posture_lab.py --stream-url "http://<ip>/stream" \
  --no-window --max-seconds 1800 --auto-calibrate-seconds 5 --auto-rounds 20 \
  --subject S01 --distance 60 --lighting office
# 5) 转发（另开终端，先起 posture_lab）
./tools/hardware_lab/scripts/lab.sh bridge --device-id s3cam-posture-01 --model desk-dock-s3 \
  --format posture-events --source file:../posture_lab/data/events/<session>.jsonl --follow \
  --presence --synthesize-hello --hold --weight-url http://192.168.2.174:81 \
  --tds-url http://192.168.2.174:81 --tds-interval 5 \
  --audio-url http://192.168.2.174:81 --audio-clip-dir /tmp/sbclips \
  --drink-detect --drink-on-scale --calibration-error-g 0.1 --heartbeat-interval 3
```

- `--stream-url` 先试 OpenCV/FFMPEG 解 `/stream`（打不开或首帧读失败即降级），然后轮询 `/jpg`（`JpegPollerSource`，5 秒无首帧退出码 2）。
- `--auto-rounds N`：每 N 秒一轮 5 帧，抓满即清 pending，不需要人标 GT；`round_captured` 带 `score`，bridge 直接转发。
- `secrets.h` 放**工程根目录**（`-I${PROJECT_DIR}` 才会被 `__has_include` 看见），从 `desk-dock-s3/secrets.h.example` 复制，换真实 **2.4 GHz** SSID/密码，**删掉 `WIFI_CHANNEL 6`**；gitignored，不提交不打印。已保存的 Mac Wi-Fi 密码可用 `security find-generic-password -s AirPort -a "<SSID>" -w` 取（可能弹钥匙串授权框），用完即删。
- 没有 `secrets.h`/STA 失败时降级 SoftAP：SSID `s3cam-posture` / 密码 `posture1234` / IP `192.168.4.1`，串口同时打印板子扫到的 2.4 GHz 列表；Mac 连热点即可取图。
- 判据（2026-12-11 真板实测）：`psram: found=1 size=8388608` → `# cam init rc=0` → `sensor: pid=0x26` → `# wifi sta ip=192.168.2.174 rssi=-53` → `# http ready`；`curl /jpg` 200 / 640×480；`/stream` OpenCV ≈14 fps。首帧可能偏黑（曝光未收敛），等 5 s。
- **喇叭测试音（2026-12-12 实测出声）**：固件同时初始化 I2S0 TX，`GET /tone` 播 1 kHz / 1 s。接线 BCLK=GPIO40、LRC=GPIO41、DIN=GPIO42、SD→3V3（悬空=静音）、GAIN 悬空、Vin 5V、GND 共地；喇叭接模块蓝色端子 +/−（BTL，任一端不得接 GND/VCC）。`curl http://<ip>/tone` 返回 `{"tone":1000,"ms":1000,"ok":true}` 后靠人耳确认；`/jpg`、`/stream` 不受影响。
- **提醒播放闭环（2026-12-12 实测）**：后端调度器 `reminder/command` → bridge（`--audio-url http://<ip>`）→ 真板播报 → 回 `reminder action=spoken`。实测同一 `request_id` 行由 `sent` 更新为 `spoken`，App `/reminders` 显示 `today_count=1 / last 13:19 / next 13:49`。`/play` 是内置提示音（drink 上行三音、posture 双短音+低音）；整句语音走 `/playurl`：`bridge --tts`（macOS `say -v Tingting` + `afconvert` 16 kHz mono PCM）或 `bridge --audio-clip-dir <dir>`（`<dir>/{drink,posture}.wav`，可用 `tools/hardware_lab/scripts/make_voice_clips.sh` 生成），bridge 起临时 HTTP 服务自动探测本机 LAN IP 供板子拉流，`--audio-timeout` 默认 15 s。2026-12-12 两种都实测 `audio posture wav -> {"ok":true}` → `spoken`（DB id 67/68），播完 `/jpg` 200。`say -v Flo/Eddy` 念中文只出 ~0.14 s，别用。`bridge --audio-url` 需同时带 `--presence --hold`，否则设备离线、调度器不会下发。
- **称重 HX711（2026-12-12 实测读取+标定）**：模块 7916042F（5 kg 秤架自带）接摄像头板空闲脚 DT=GPIO1、SCK=GPIO2、VCC=3V3、GND 共地；秤架红/黑→E±、绿/白→A±（以丝印为准）。`GET /weight` 返回 `{"ok","ready","raw","weight_g","scale","offset"}`，`?tare=1` 去皮、`?scale=<counts/g>` 标定，均存 NVS。标定公式：空载去皮 → `scale=(加载后raw - offset)/克数`；本板 200 g 实测 `offset=417841`、中位 raw=498119 → **`scale=401.39 counts/g`，连续 5 次 199.9–200.0 g**。**卸载 200 g 后零漂约 -3 g，空载重新去皮（offset=416628）后回到 -0.1~+0.1 g**；换载后先 `?tare=1`，`scale` 不用重标。HX711 约 10 Hz，接口 `wait_ready_timeout(300 ms)+read_average(3)`，连发三次均 `ready:true`；空载 raw ≈417.8k、噪声约 ±40。DOUT 常高时不 `begin/read`（避免阻塞），只报 `ready:false`。**2026-12-13 修复唤醒坑**：PD_SCK 被高电平保持 >60µs 会让 HX711 进掉电态，回到低电平后首次转换约需 400ms；初始化必须把 SCK 拉低一次并保持、轮询 DOUT 最多 500ms，成功后 `begin()`；**不要每次 `/weight` 都用 INPUT_PULLUP 探 SCK 再立刻查 DOUT**，那等于每秒把模块重新打回掉电。修复后启动日志 `# hx711 ready scale=401.3900 offset=416004`，空载 `ready:true raw≈415.6k`，bridge/后端/App 重量恢复。`/weight` 同时注册 81 口，`/stream` 占用时仍可读；`/jpg`、`/play` 不受影响。详见 `tools/hardware_lab/firmware/smart-bottle-s3/README.md`。
- **称重→后台/App（2026-12-12 实测）**：bridge 新增 `--weight-url http://<ip>:81`（`--weight-interval` 默认 5 s），轮询 `/weight` 并写入 heartbeat 的 `weight_g`；heartbeat 默认 30 s，演示用 `--heartbeat-interval 3`。实测空载时后端 `devices.weight_g=0`、`device_heartbeats` 每 5 s 一行 0–1 g，App 进程内 `Device.weightG=0`；放 50 g 砝码后板子读 51.0–51.2 g，后端/心跳/App 均变 51，5 s 内完成 0→51。**单点 200 g 标定在 50 g 偏高约 1.1 g，低载段需 50 g+200 g 双点修正；当前保留 200 g 标定。**同 device_id 只能跑一条 bridge（同 MQTT client_id 互踢）；把 `--weight-url`、`--tds-url` 加到现有 posture-events bridge 即可一条桥同时发坐姿、重量和 TDS。**不接 TDS 时才加 `--no-water`；接 TDS 时 `--tds-url` 与 `--no-water` 互斥。** **`ready:false` 时 bridge 视为轮询失败并保留上一次 `weight_g`；秤掉线时 App 会继续显示旧剩余量，不能只看 App 判断称重在线。** `--calibration-error-g 0.1` 仍保留。
- **TDS→bridge→后端/App（2026-12-13 实测）**：bridge 新增 `--tds-url http://<ip>:81`（`--tds-interval` 默认 5 s），轮询 `/tds`，用返回的 `mv` 按 DFRobot 曲线（25°C 参考，未标定）换算 `tds_ppm`；首次成功前不发布任何水质字段，成功后 heartbeat 只带 `tds_ppm`，不再带模拟水温/浊度/电量。实测盐水 `2400mV → 668ppm`，后端 `devices.tds_ppm=668`、`water_readings` id 1 `source=heartbeat`；MQTT 发 `measure_water` 后 id 2 `source=measure` 也是 668 ppm；App 首页显示「水质 668 ppm / 偏高」。`measure_water` 在首样本前回 `water_sensor_unavailable`。与 `--no-water` 同时设置会直接报错。
- **TDS/ADS1115（2026-12-13 实测原始值）**：TDS Board V1.0 的 `A/AOUT` 直连 ADS1115 **AIN1**（`+`→5V、`-`→GND、`T1` 悬空）；ADS1115 VDD=3V3、GND 共地、**ADDR→GND（0x48）**、SDA=GPIO21、SCL=GPIO38、量程 ±4.096V。`GET /tds` 返回 `{"ok":true,"ready":true,"addr":"0x48","channel":"AIN1","raw":2512,"mv":314.00}`（清水），同一杯水加盐后 `raw=19200/mv=2400.00`（超过模块 0–2.3V 标称上限，只验证响应）；80/81 口都注册；启动串口打印 `# i2c device 0x48`。T1 是 DS18B20 数据脚，不接不影响 AOUT。详见 `tools/hardware_lab/firmware/smart-bottle-s3/README.md`。
- **喝水联动（2026-12-12 实现，状态机 40 tests + TDS 7 tests = 47 tests OK）**：`--drink-detect`（需配 `--weight-url`）用同一份称重样本。默认模式：稳定 ≥10 g 持续 3 s 记基线，掉到 10 g 以下算端起，放回后少 ≥15 g → `drank`、多 ≥15 g → `refill`、差 ≤5 g 不记，离开 ≥20 min → `away`。**本机实际用法是不端起、直接在秤上喝/倒，真机 bridge 固定 `--drink-on-scale`：纯稳定差值，减少 ≥15 g 记 `drank`，增加 ≥15 g 记 `refill`，不套用 10 g 端起阈值，重量可低于 10 g 或为 0；加减砝码等同加水，符合当前产品规则。** 事件发 `.../drink`，后端写 `drink_events`，App 首页/喝水页读取。2026-12-12 实测：79.9→59.5 g 记 20 ml；59.5→8.8 g 因旧 on-scale 路径仍套 10 g 阈值被误判为 `lifted`，修复后补记 50 ml（DB id 5），App **3 次/90 ml**。23:36 空载 8.5 g `?tare=1` 归零（offset 416004），容量按 **500 ml**，剩余=当前秤重；App 首页/设备页显示“剩余 / 容量”（容量暂为 App `Device` 模型常量 500 ml，未做服务端配置）。本机清理：删除 5 台模拟设备，后台只剩 s3cam-posture-01（名「智能水杯真机」），清空 32 条假水质/458 条心跳水质字段/旧 retained state；2026-12-12 当时 App 显示「水质未测」，2026-12-13 接 TDS 后已显示 668 ppm。
- 板子 HTTP 服务**单客户端**：lab 占着 `/stream` 时外部 `curl /jpg` 会超时（http=000），不代表板子挂了。`/stream` 也可能静默卡死（帧时间戳长时间不更新 → 日志 `camera read failed; stopping`，lab 正常退出）；判断在跑看 `pgrep -f posture_lab.py` 与最新 events 文件，重起会话即可，无需重启板子。
- **摄像头→喇叭实时联动（2026-12-12 实测）**：bridge 加 `--slouch-remind`（`posture-events` 收到 `kind=slouch` 立即播 posture 语音，`--slouch-cooldown` 默认 15 s，演示可 10 s）。固件把 `/tone`、`/play`、`/playurl` 同时注册到**音频专用 81 口**（第二个 httpd 实例）：`/stream` 被 posture_lab 占住时 80 口音频会超时，81 口独立可用（实测流保持时 `:81/play` 0.71 s、`:81/playurl` 2.2 s 播完 2.28 s WAV）。演示视频跑法：`posture_lab --stream-url ... --auto-rounds 3 --round-frames 3 --round-interval 1`（约 5 s 一轮；窗口 “Posture Lab”，按 `c` 重做 5 s 校准）+ `bridge ... --audio-url http://<ip>:81 --audio-clip-dir /tmp/sbclips --slouch-remind`；App 音量设 100。校验出声可用 Mac 麦克风 ffmpeg 录音 + volumedetect（语音段 RMS 明显高于静音）。**slouch 播报是本地钩子，不生成后端 `reminder_events`，App 提醒计数不增加**；后端提醒仍是定时器（非单轮触发）。

## Wokwi 网页

- S3 项目：<https://wokwi.com/projects/482635302091211777>
- 本地工程：`tools/hardware_lab/firmware/desk-dock-s3/{diagram.json,sketch.ino,libraries.txt}`
- 详细：`docs/hardware-simulation/wokwi-web.md`；Wokwi 文档：<https://docs.wokwi.com/>
- Wokwi for VS Code（推荐实时）：打开 `tools/hardware_lab/wokwi_vscode/`，F1 Start Simulator，RFC2217 端口 4000；`lab.sh bridge --source serial:rfc2217://localhost:4000 --idle-timeout 60`（串口静默自动下线）。模拟器标签页必须可见。
- Wokwi 虚拟 WiFi（`Wokwi-GUEST`，空密码，信道 6）免费；公共 IoT Gateway 只出站、无 ICMP，TCP/UDP 放行。所以 **方案 B**：放 `secrets.h`（`MQTT_URI=ws://175.24.165.179:8080/mqtt`、`MQTT_USER=device`、`DEVICE_ID=client_id`）后固件自己连云端，串口出现 `# direct MQTT connected`，不需要 bridge。1883 公网未放行；连本机/入站才要付费 Private Gateway（方案 B 不需要）。
- Wokwi 网页不能直连本机 MQTT 且项目文件公开，不能放 `secrets.h`；网页一律走日志回放/bridge。直连只在 VS Code/真板。
- Wokwi 无 ADS1115 官方件：TDS/浊度用 ESP32 ADC+电位器；真板走 ADS1115。
- Wokwi 无 ESP32-CAM 板、无任何 camera part（OV2640/OV7670），S3 的 I2S 标 ❌ Not implemented，无 LCD_CAM 条目；官方 feature request 仍 open。付费也不解锁外设——摄像头用 `tools/posture_lab` / 真板。
- C3 Wokwi 项目仅 legacy；真实/虚拟主线统一 S3。

## 串口桥

固件每行输出 `SBJSON:{...}`。桥把 `hello/status/heartbeat/ota/*` 发到标准 topic，`telemetry` 发到 `.../lab/telemetry`：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:../device_sim/samples/desk-dock-serial.jsonl \
  --replay-delay-ms 300 --hold
```

- `--source` 支持 `stdin`、`file:`、`serial:/dev/cu.usbmodem...`。
- 桥不实现 OTA：收到 `ota/command` 默认回报 `failed/ota_unsupported`；用 `sb-sim run` 验证真实 OTA。
- `--audio-url http://<板子IP>`：提醒闭环用。收到 `reminder/command` 先播报（音量取 settings），成功才回 `spoken`；失败回 `skipped/audio_unavailable`。不配则维持模拟回执。
- `--tts` / `--audio-clip-dir <dir>`：整句语音（`/playurl` 流式 WAV）。预置优先于 TTS，缺 `<scene>.wav` 才回落 `--tts`，再缺才回 `/play` 提示音。`--tts-voice` 默认 `Tingting`，可 `--tts-drink-text`/`--tts-posture-text` 改词；`--audio-serve-host` 覆盖自动探测的 LAN IP。
- 同一 `device_id` 只能有一个进程（MQTT `client_id` 冲突会反复离线）。

## 水质状态与趋势

`heartbeat` 可选字段：`water_temp_c`、`tds_ppm`、`turbidity_ntu`、`battery_pct`、`distance_cm`。

- 后端存储到 `devices` / `device_heartbeats`，启动时自动 `ALTER TABLE` 补列（`server/app/db/session.py`）。
- 设备详情「设备信息与硬件状态」显示水温/TDS/浊度/电量/距离/重量/校准误差；TDS 按 300/500 ppm 分好/中/差。
- 下方「水质趋势（最近心跳）」用最近 60 条心跳画 TDS/浊度 Sparkline；心跳表也有水质列。
- 示例：`sim-base-01` = 25.0 °C / 138 ppm（好）/ 0.8 NTU / 86%；`wokwi-dock-01` 用串口桥/网页日志，手动拖电位器可变。

## OTA 演示

- 正常 OTA：`lab.sh e2e --device-id e2e-dock-01 --full`；legacy C3 回归可加 `--model bottle-base-c3 --device-id e2e-base-01`。
- 串口桥拒绝 OTA：对 `wokwi-dock-01` 创建部署，预期 `failed` + `ota_unsupported`。

## 验收

```bash
cd server && uv run ruff check app tests && uv run pytest -q          # 48 tests
cd admin && npm run lint && npm run build
cd tools/device_sim && uv run python -m unittest discover -s tests -v # 47 tests
cd tools/posture_lab && .venv/bin/python -m pytest -q                 # 11 tests
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 --email e2e-app@test.dev --email-code "$APP_EMAIL_CODE" --admin-email "$ADMIN_EMAIL" --admin-code "$ADMIN_CODE" --timeout 90
cd .. && flutter analyze && flutter test                                  # 42 tests
```

## 常见坑

- 本机 Docker Hub 不可达：`lab.sh` 已固定 daocloud 的 nginx/mosquitto 镜像。
- host 跑 E2E 必须 `MQTT_HOST=127.0.0.1`；`lab.sh e2e` 已处理。`e2e_app.py` 用 `--email-code` 完成 App 登录（从邮件或 `docker logs sb-backend` 取）；管理员登录走邮箱验证码：`--admin-send-code --admin-email <邮箱>` 发码后用 `--admin-code` 传入，拿绑定码。
- 在 `sb-backend` 容器内用 paho/aiomqtt 探 broker 时主机名是 `mosquitto`，`127.0.0.1` 会 ConnectionRefused（容器内 loopback 不是宿主机端口映射）。跨账号订阅验证看 SUBACK：128=拒绝，0=放行。
- `deploy/.env`、`deploy/mosquitto/data/dynamic-security.json` 所在卷、`firmware/**/secrets.h` 都是本地 secret，不要提交/打印。
- 端口冲突：8080/1883/3000 只绑 loopback；先 `lsof -nP -iTCP:<port>`。
- Wokwi 网页不能连本机 MQTT：必须保存串口日志后用 `lab.sh bridge` 回放。网页也无法直连云端（项目文件公开，不能放 `secrets.h`）；直连走 VS Code/真板。
- 直连版串口无 `# direct MQTT connected`：查 `MQTT_URI`（`ws://…:8080/mqtt`）、`DEVICE_ID==client_id`、device 密码、Wi-Fi 用 `Wokwi-GUEST`/信道 6。WS 握手 502 = 缺 `Sec-WebSocket-Protocol: mqtt`（esp-mqtt 默认带）。
- Wokwi 串口没有 `SBJSON`：检查 115200、库安装、diagram/sketch 是否对应。
- **真板 USB 没有串口输出**：少 `-DARDUINO_USB_CDC_ON_BOOT=1`；板上没有 CP210x/CH34x，Arduino 固件必须开 HWCDC。
- **`psram: size=0`**：`board_build.memory_type` 不对。N16R8 用 `qio_opi`（板 json 默认拼出 `qio_qspi` 会丢 PSRAM），并加 `-DBOARD_HAS_PSRAM`。判据用 `esp_psram_get_size()`，`psramFound()` 在 `CONFIG_SPIRAM_BOOT_INIT` 下恒真。
- **esptool 连不上（MicroPython 板）**：4001 端口不是 ROM 协议，`--before usb-reset`/1200bps touch/REPL 里拉 GPIO0 再 reset 全无效；必须**手动按住 BOOT → 点 RST → 松开**。烧过一次 Arduino 固件后 USB-Serial-JTAG 可用 `--before usb-reset` 自动进 ROM，不用再按 BOOT。`read-flash`/`write-flash` 用 `--before no-reset --after no-reset` 保持下载模式，四个镜像一次 `write-flash` 写完。
- **USB-Serial-JTAG 烧完不重启**：esptool v5.4.0 `--after hard-reset` 只打印 `Hard resetting via RTS pin...`，芯片实际仍停在下载模式（下次连接报 `Stub flasher is already running`，app 不跑）；改用 `--after watchdog-reset` 实测启动成功。`--after usb-reset` 不是合法值（只有 `--before usb-reset`）。
- **摄像头固件反复重启，`assert failed: xQueueSemaphoreTake queue.c:1709 (( pxQueue ))`**：`httpd_start()` 内部 `socket()` 时 lwIP 未初始化。只初始化了摄像头、没调任何 `WiFi.mode()/begin()` 时必崩（栈：`httpd_server_init` → `lwip_socket` → `sys_mutex_lock`）。修复：`httpd_start()` 之前先 `WiFi.mode(WIFI_STA)` 或 `WiFi.mode(WIFI_AP)`——`esp_netif_init()` 只在这些调用里发生。
- **根目录 `secrets.h` 不生效**：`__has_include("secrets.h")` 从 `src/main.cpp` 出发只搜 `src/` 与 `-I` 路径；`platformio.ini` 要有 `-I${PROJECT_DIR}`。判据：clean build 后 `strings .pio/build/.../firmware.elf | grep <SSID>` 应为 1。改 `secrets.h` 后 PlatformIO 不会自动重编，要 `pio run -t clean` 或删 `.pio/build/.../src`。
- **SCCB 扫不到摄像头**：XCLK 必须 ≥2 MHz 才应答（1 MHz 失败）。`I2C.scan()` 返回 48=0x30 是摄像头，不是 ADS1115。
- **`posture-events` 设备不上线**：该格式默认 `presence=False`，必须显式 `--presence`。
- **`posture-events --follow` 别指望 `--hold` 发心跳**：file 源是 `while True`，`--hold` 永远到不了；心跳靠 `bridge._heartbeat_loop` 线程。没有它 90 s 无 posture 就离线，App「抽查」409。
- **bridge 找不到 events 文件**：`lab.sh bridge` 会 cd 进 `tools/device_sim`，`file:` 路径相对那里写（`file:../posture_lab/data/events/...`）。

## 边界

- 已验证：双型号云端模拟、Wokwi 串口桥、方案 B 固件直连（双模式编译 + device 凭证经 `ws://…:8080/mqtt` 发布 hello/status/heartbeat 并云端落库、`ota/command`+`command` SUBACK granted）、OTA 拒绝、双模型 OTA E2E、管理端水质展示/趋势、App 账号登录+绑定码绑定+每用户 app MQTT 联调（本机与云端）、提醒调度/命令回执、后端 48 tests、admin build、**真板 OV2640 出图**（STA `192.168.2.174`，`/jpg` 200 / 640×480，`/stream` OpenCV ≈14 fps，`posture_lab` 30 s 处理 349 帧）、SoftAP 降级（`s3cam-posture`/`192.168.4.1`）、**MAX98357A 测试音**（I2S GPIO40/41/42，SD→3V3，`/tone` 1 kHz/1 s 实测出声）、**提醒→真板出声→回执闭环**（`bridge --audio-url` + `/play`，2026-12-12 实测）、**TTS/预置语音→`/playurl`→回执**（Tingting 与 `--audio-clip-dir`，2026-12-12 实测）、**音频 81 口并发**（流保持时仍可播报）、**slouch→即时播报**（合成事件实测）、**HX711 `/weight` 读取/去皮/200 g 标定/81 口并发**（2026-12-12 实测，`scale=401.39`）、**HX711→bridge→后端/App 重量链路**（`--weight-url` 实测 DB 与 App `weightG` 同步）、**ADS1115/TDS `/tds` 原始值 + bridge 换算**（2026-12-13 实测 I2C 0x48；清水 314mV，加盐后 2400mV；`--tds-url` 换算 668ppm，后端/App 显示 668ppm；未标定/未温补）、**喝水检测状态机/`--no-water`**（47 tests OK；默认端起/放回，`--drink-on-scale` 纯差值且不套 10 g 阈值；真机 20 ml + 50 ml 落库，App 3 次/90 ml；容量 500 ml、剩余=秤重；本机后台已删 5 台模拟设备，仅剩真机 `s3cam-posture-01`；2026-12-13 接 TDS 后 App 显示 668 ppm）。
- 未验证：Wokwi 模拟器内直连整链路（需 VS Code 手动 Start Simulator）、真板面包板、**真板坐姿准确率**（出图已验：`/jpg` 640×480、`/stream` ≈14 fps）、App 录音上传/后端音频文件下发、BLE/无线充、真实 OTA flash。
- 详细材料：`docs/hardware-simulation/`；Obsidian 归档：`docs/obsidian/硬件模拟环境.md`。
