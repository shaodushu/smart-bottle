# 喝一杯水（smart-bottle-s3）· OV2640 over WiFi for Mac-side posture inference

真板：**ESP32-S3-N16R8-CAM**（16 MB flash / 8 MB PSRAM）。从 1.0.8 起，OV2640 可选。

### 1.0.8 无摄像头启动与复测

摄像头初始化失败时会记录错误，继续初始化 I2S、HX711、ADS1115 和网络。
在连接 WiFi 之前，115200 波特率串口会打印一行 `# fw=1.0.8 camera=… i2s=… hx711=… ads1115=…`。
各项 1 表示初始化成功或收到地址应答，0 表示当时未就绪。I2S 初始化成功无法证明功放已接入。
ADS1115 仅检查 0x48 应答，称重读数还需通过 `/weight` 加载和卸载已知重量验证。

联网后用 `GET /status` 查看 `camera_ready`、`i2s_ready`、`hx711_initialized`、`ads1115_present`。
无摄像头时，`/jpg` 和 `/stream` 应返回 HTTP 503，坐姿抓拍命令应报告 `camera_unavailable`。
确认其他接口和 MQTT 心跳仍可用，观察是否再次欠压复位。电脑摄像头采集由电脑端单独运行。

1.0.7 源码基线为 Git 提交 `8f6206b27e0b916e206f2b373e5b42ddd4bc753b`。
在本目录执行 `git show 8f6206b:tools/hardware_lab/firmware/smart-bottle-s3/sketch.ino` 可查看旧版。
源码不包含设备闪存中的配网信息或校准数据。

这块板做五件事：把摄像头画面变成 HTTP JPEG、用 I2S 驱动 MAX98357A 播报、用 HX711 读称重、用 ADS1115 读 TDS 原始电压，以及**直连 MQTT 上报在线状态/心跳**（固件 1.0.1 起 `hello/status/heartbeat/LWT`；1.0.2 起心跳带上 HX711 重量 `weight_g` 与 ADS1115 TDS `tds_ppm`）。**坐姿识别跑在 Mac 上**
（`tools/posture_lab`，MediaPipe PoseLandmarker），识别结果经
`sb-sim bridge --format posture-events` 上云，最后到 App。

不做 S3 端侧推理；摄像头占用 GPIO4–18，可共存的只有 I2S（GPIO40–42）、HX711（GPIO1/2）
和 ADS1115 I2C（GPIO21/38，见下文）。

## 端点

| 路径 | 内容 |
| --- | --- |
| `/jpg` | 单帧 `image/jpeg`（640×480；无 PSRAM 时 320×240） |
| `/stream` | `multipart/x-mixed-replace` MJPEG，`tools/posture_lab` 读这个 |
| `/status` | `{"wifi","rssi","psram","frames","fps"}` |
| `/tone` | 播放 1 kHz / 1 s I2S 测试音，返回 `{"tone":1000,"ms":1000,"ok":true}` |
| `/play` | `?scene=drink\|posture&volume=0-100`，播放提醒场景提示音 |
| `/playurl` | `?url=http://...&volume=0-100`，从 HTTP 拉取 16-bit PCM WAV 并流式播放 |
| `/weight` | HX711：`{"ok","ready","raw","weight_g","scale","offset"}`；`?tare=1` 去皮，`?scale=<counts/g>` 标定 |
| `/tds` | ADS1115 AIN1：`{"ok","ready","addr","channel","raw","mv"}`（TDS 原始电压；固件心跳按 DFRobot 曲线换算 `tds_ppm`，bridge `--tds-url` 仍可换算） |
| `/` | 一行纯文本说明 |

**音频/称重/水质专用端口 81**：`/tone`、`/play`、`/playurl`、`/weight`、`/tds` 同时注册在第二个 `httpd` 实例的 **81 口**。板子每个 httpd 实例单客户端——posture_lab 占着 80 口 `/stream` 时，80 口 `/playurl` 会排队超时；81 口有独立任务与 socket，实测 `/stream` 保持连接时 `:81/play` 0.71 s 返回、`:81/playurl` 2.2 s 播完 2.28 s 的 `posture.wav` 并返回 `{"ok":true}`、`:81/weight` 正常返回样本，同时 80 口 `/play` 超时（http=000）。`sb-sim bridge --audio-url http://<ip>:81`。

## 接线（CAMERA_MODEL_ESP32S3_EYE）

FPC 排线直插，无需跳线。引脚由固件写死：

| 信号 | GPIO | | 信号 | GPIO |
| --- | --- | --- | --- | --- |
| XCLK | 15 | | D0 | 11 |
| SIOD | 4 | | D1 | 9 |
| SIOC | 5 | | D2 | 8 |
| VSYNC | 6 | | D3 | 10 |
| HREF | 7 | | D4 | 12 |
| PCLK | 13 | | D5 | 18 |
| PWDN | -1 | | D6 | 17 |
| RESET | -1 | | D7 | 16 |

> 这些引脚在 `desk-dock-s3` 里是 HX711/按键/蜂鸣器/超声/OLED 的全部引脚，
> 所以**摄像头和 dock 外设不能同时接**。
>
> SCCB 只在 XCLK ≥2 MHz 时才应答（MicroPython 下实测 1 MHz 失败、2 MHz 起通过）；
> 固件用 20 MHz。

## 喇叭测试音（MAX98357A）

`/tone` 走 I2S0 标准模式（16 kHz / 16-bit / 立体声），推动 MAX98357A。接线
（2026-12-12 真板实测出声）：

| MAX98357A | ESP32-S3 | 说明 |
| --- | --- | --- |
| LRC | GPIO41 | 左右声道时钟 |
| BCLK | GPIO40 | 位时钟 |
| DIN | GPIO42 | 数据 |
| GAIN | 悬空 | 默认 9 dB |
| SD | 3V3 | 悬空 = 芯片静音关断 |
| GND | GND | 共地 |
| Vin | 5V | 功放供电 |
| 喇叭 | 蓝色端子 + / − | BTL 差分输出，任一端都不可接 GND/VCC |

```bash
curl http://<ip>/tone        # 响 1 秒，返回 {"tone":1000,"ms":1000,"ok":true}
```

`ok:true` 只代表 I2S 数据已写出，是否出声还要人耳确认。摄像头照常工作，
`/jpg`、`/stream` 不受影响。

### 提醒提示音 `/play`

`GET /play?scene=drink|posture&volume=0-100` 播放 0.7–0.9 s 的场景提示音：
drink 为上行三音（880/1175/1568 Hz），posture 为双短音 + 低音（988/988/784 Hz），
音量按 0–100 缩放。返回 `{"scene":...,"volume":...,"ok":true}`；`scene` 非法返回 400。

板子不存音频文件、不做 TTS；`/play` 播放的是内置提示音 fallback。

### 语音播放 `/playurl`

`GET /playurl?url=http://<host>/<clip>.wav&volume=0-100`：固件用 `esp_http_client`
拉取 WAV，解析 RIFF/`fmt `/`data`，要求 **PCM 16-bit、单声道或立体声**；按 `fmt `
里的采样率重配 I2S 时钟（16 kHz 常用），边读边写 I2S，播完返回
`{"ok":true}`。失败返回 500 + `{"ok":false,"error":...}`；只接受 `http://`。
单声道会自动复制成双声道，`volume` 按 0–100 缩放。

```bash
# 16 kHz 单声道 PCM WAV（macOS 生成）
say -v Tingting -o /tmp/a.aiff '坐直一点，别驼背。'
afconvert -f WAVE -d LEI16@16000 -c 1 /tmp/a.aiff /tmp/posture.wav
python3 -m http.server 8099 --bind 0.0.0.0   # 在 /tmp 下起服务
curl 'http://<ip>/playurl?url=http://<Mac-IP>:8099/posture.wav&volume=60'
```

实测（2026-12-12）：板子从 Mac `GET /posture.wav` 200，`/playurl` 同步阻塞
≈2.9 s（与 2.96 s 音频一致）后返回 `{"ok":true}`，播完 `/jpg` 仍 200。
`sb-sim bridge --tts` / `--audio-clip-dir` 就是用这个端点播放整句语音；
`/playurl` 播放期间板子 HTTP 是单客户端，同时抓图会等待。

## 称重（HX711）

HX711（7916042F，5 kg 秤架自带）接在摄像头没占用的 GPIO1/2。2026-12-12 真板实测读取成功：

| HX711 | ESP32-S3 | 说明 |
| --- | --- | --- |
| DT / DOUT | GPIO1 | 数字输出 |
| SCK | GPIO2 | 时钟 |
| VCC | 3V3 | 与 MAX98357A 的 SD 等共用 3V3；若改接 5V，DT 先串 1 kΩ 再进 GPIO1 |
| GND | GND | 与摄像头、功放共地 |
| E+ / E− | 秤架红线 / 黑线 | 激励电压 |
| A+ / A− | 秤架绿线 / 白线 | 差分信号，颜色与丝印不符时以模块丝印为准 |

```bash
curl 'http://<ip>/weight'            # 读一次；连续快速请求也可用（内部最多等 300 ms）
curl 'http://<ip>/weight?tare=1'     # 当前载荷清零，offset 写入 NVS
```

返回：

```json
{"ok":true,"ready":true,"raw":416628,"weight_g":0.0,"scale":401.39,"offset":416628}
```

- **未标定时 `scale=1.0`，`weight_g` 等于原始计数，不是克。** 必须用已知重量标定一次。
- 标定：空载 `?tare=1` 记下 `offset` → 放已知砝码（如 200 g）读 `raw` → `scale = (raw - offset) / 200` → `curl 'http://<ip>/weight?scale=<scale>'`。`scale` 与 `offset` 都存 NVS（namespace `hx711`），重启不丢。
- **整片烧录会清掉 `hx711` NVS**（标准接入流程 `flash_device --mode full` 擦整片）：2026-12-15 `bottle-0001` 重烧后 `/weight` 读回 `scale=1.0000 offset=0`，若直接进心跳会把约 41 万原始计数当成 41 万克。固件 1.0.2 起心跳在 `scale=1`（未标定默认值）时省略 `weight_g`；真机已恢复 `?scale=401.39&tare=1`（新 `offset=414186`），`/weight` 读 0.2 g、心跳 `weight_g=0`。每次整片烧录后需要按上一条重新标定/去皮。
- HX711 转换率约 10 Hz；接口用 `wait_ready_timeout(300 ms)` + `read_average(3)`，同一秒内连发三次都返回 `ready:true`。模块未接/接线松时 DOUT 一直为高，固件**不会卡在 `begin()/read()`**，只返回 `ready:false`（启动日志 `# hx711 not ready`）。
- **2026-12-13 唤醒坑修复**：PD_SCK 被高电平保持 >60 µs 会让 HX711 进入掉电态，回到低电平后首次转换约需 400 ms。旧逻辑在 SCK 悬空/被拉高时直接放弃，或每次 `/weight` 用上拉探针反复拉高 SCK，会让模块每秒重新掉电、永远等不到 DOUT 变低。现在 `initHx711()` 第一次把 SCK 拉低并保持，轮询 DOUT 最多 500 ms，之后再 `begin()`；实测启动日志 `# hx711 ready dt=1 sck=2 scale=401.3900 offset=416004`，空载 `/weight` 返回 `ready:true raw≈415.6k weight≈-1.0 g`，bridge/后端/App 恢复真实重量。
- 2026-12-12 实测：空载 raw ≈ 417.8k、计数噪声约 ±50；`?tare=1` 后 `weight_g` 归零；`/stream` 被占用时 `:81/weight` 仍能返回样本；`/jpg` 仍为 640×480，`/play` 照常 `ok:true`。**200 g 砝码标定结果：`scale=401.3900 counts/g`、`offset=417841`，连续 5 次读数为 199.9–200.0 g**（已写入本板 NVS）。卸载 200 g 后出现约 **-3 g 零漂**，空载重新 `?tare=1` 后 `offset=416628`，读数为 -0.1~+0.1 g；即砝码取下后建议重新去皮。**50 g 砝码实测 51.0–51.2 g（偏高约 1.1 g）；单点 200 g 标定在低载段有约 2% 误差，需要 50 g+200 g 双点重算 `scale`。**

## 水质（ADS1115 + TDS Board V1.0）

TDS 模块的模拟输出走 ADS1115 AIN1，I2C 用摄像头没占用的 GPIO21/38（2026-12-13 真板实测 0x48 应答）：

| ADS1115 | ESP32-S3 | 说明 |
| --- | --- | --- |
| VDD | 3V3 | 逻辑/ADC 供电 |
| GND | GND | 与摄像头、功放、HX711、TDS 共地 |
| ADDR | GND | 固定地址 **0x48** |
| SDA | GPIO21 | 100 kHz，模块板载上拉 |
| SCL | GPIO38 | 100 kHz |
| AIN1 | TDS `A` / AOUT | 0–2.3 V 直连，**不分压** |

| TDS Board V1.0 | 接到 | 说明 |
| --- | --- | --- |
| `+` / VCC | 5V | 规格 3.3–5.5 V |
| `-` / GND | GND | 共地 |
| `A` / AOUT | ADS1115 AIN1 | 模拟输出 |
| `T1` | 悬空 | DS18B20 温度补偿脚；本期不接、不做温补 |
| 探头 2Pin | TDS 探头 | 板子和接头不防水，只有探头可入水 |

```bash
curl http://<ip>/tds
# 2026-12-13 接好后实测：
# 清水：{"ok":true,...,"raw":2512,"mv":314.00}（连续 5 次一致）
# 同一杯水加盐后：raw=19200、mv=2400.00（2 次 2398–2400）
```

- 清水 → 盐水从 **314 mV 升到 2400 mV**，说明 TDS 前端和 AIN1 链路正常；盐水已超过模块标称
  0–2.3 V 上限，只用于验证响应，不用于标定。
- 固件启动时扫描 I2C，实测串口打印 `# i2c sda=21 scl=38` / `# i2c device 0x48`；找不到时 `/tds` 返回
  `{"ok":false,"ready":false,...,"error":"ads1115_read_failed"}`。
- 量程固定 **±4.096 V**（0.125 mV/LSB），TDS AOUT 最高 2.3 V，不会削顶。
- **`/tds` 端点只输出原始值 `raw` / `mv`，不做温度补偿。** 固件 1.0.2 起 MQTT 心跳用与 `sb-sim bridge --tds-url` 相同的 DFRobot 曲线（25°C 参考）把 `mv` 换算成 `tds_ppm`（`tdsPpmFromMv()`，与 `tools/device_sim/sb_sim/bridge.py::tds_ppm_from_mv()` 一致）；ADS1115 读失败或无应答时心跳省略 `tds_ppm`。绝对值没有用标准液标定，只能看趋势。2026-12-15 实测干探头/悬空时 `mv` 会在 362–1108 mV 漂移（对应 78–225 ppm），心跳换算值与 bridge 公式一致；入水测量仍需标准液验证。
- T1 悬空不影响 AOUT；以后接 DS18B20 时确认 T1 对 VCC 是否有板载 4.7 kΩ 上拉。

### 接到 App / 后台

固件 1.0.1 起自己连 MQTT 上报在线状态与心跳；1.0.2 起心跳直接带上 HX711 重量 `weight_g` 与 TDS `tds_ppm`（见下节「IoT MQTT 上报」），不再依赖 bridge 把重量/TDS 送到后台/App。

> 注意：固件已占用 `client_id=device_id` 的 MQTT 会话；同一个 device_id 不要再同时运行 `sb-sim bridge`，否则两边同 client_id 会互踢。需要 `--drink-detect` / 坐姿事件时，bridge 必须使用另一个 device_id（例如旧实验室 `s3cam-posture-01`）；其 `--weight-url` / `--tds-url` 仍可轮询本板 HTTP 端点，但那是该 bridge 设备 ID 的数据，与真机自身 IoT 心跳分开。

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --source stdin --hold --presence --synthesize-hello \
  --weight-url http://<ip>:81 --weight-interval 1 --heartbeat-interval 3 \
  --tds-url http://<ip>:81 --tds-interval 5 \
  --calibration-error-g 0.1 --drink-detect
```

- bridge 每 1 s `GET :81/weight`，把克数四舍五入写入 `weight_g`；heartbeat → 后端 `devices.weight_g` / `device_heartbeats` → App 设备页「台面重量」。**1.0.2 起真机自身心跳已带 `weight_g`/`tds_ppm`；bridge 仅用于独立 device_id 的饮水/坐姿事件或实验室 HTTP 轮询。**
- `--tds-url`：每 5 s `GET :81/tds`，用固件返回的 `mv` 按 DFRobot 曲线换算 `tds_ppm`（25°C 参考，未用标准液标定），只写 `tds_ppm`；**不再带模拟器的水温/浊度/电量占位**。2026-12-13 实测盐水 `2400 mV → 668 ppm`，后端 `devices.tds_ppm=668`、`water_readings` 落一行，App 首页显示「水质 668 ppm / 偏高」。`--tds-url` 与 `--no-water` 互斥，接 TDS 时不要带 `--no-water`。
- 不接 TDS 时才带 `--no-water`：heartbeat 不带任何水质字段，`measure_water` 回 `water_sensor_unavailable`，App 显示「水质未测」。
- `--drink-detect`：默认模式稳定载重先记基线；完全端起再放回，放回少 ≥15 g 发 `drank`（1 g≈1 ml），变重 ≥15 g 发 `refill`，差值 ≤5 g 不记；持续离开 ≥20 min 发 `away`。**本机实际用法是不端起、直接在秤上喝/倒，bridge 固定加 `--drink-on-scale`：纯稳定差值，减少 ≥15 g 记 `drank`、增加 ≥15 g 记 `refill`，不套用 10 g 端起阈值，重量可低于 10 g 或为 0；加减砝码也按水记账。** 事件走 `.../drink` → 后端 `drink_events` → App。bridge 日志会打印 `drink baseline/lifted/drank/refill/away`。2026-12-12 实测：79.9→59.5 g 记 20 ml；59.5→8.8 g 修复后补记 50 ml，App 今日 3 次/90 ml。空载 8.5 g 已 `?tare=1` 归零（offset 416004），容量按 500 ml，剩余=当前秤重。
- 同 device_id 只能有一个 MQTT 客户端（固件自身或 bridge 二选一；MQTT client_id 相同会互踢）。已有 `--format posture-events` 的坐姿 bridge 时，把 `--weight-url http://<ip>:81`、`--tds-url http://<ip>:81`、`--drink-detect` 加到同一条命令即可同时上报坐姿、重量、喝水和 TDS。

## IoT MQTT 上报（固件 1.0.1 起；1.0.2 加入重量/TDS）

烧录任务写入的 NVS `prov` 里有 `mqtt_uri` / `mqtt_user` / `mqtt_pass`。WiFi STA 连上且这些字段存在时，固件用 Arduino core 自带 esp-mqtt 直连（支持 `ws://host:8080/mqtt` 与 `mqtt://host:1883`），`client_id = device_id`（= `mqtt_user`）：

- 发布前缀 `smartbottle/v1/devices/<device_id>/`：
  - `hello`：`{v,type,device_id,model:"smart-bottle-s3",fw_version,chip:"esp32s3",mac}`
  - `status`（retained）：`{online:true,model,fw_version,rssi_dbm,ip,ssid,uptime_s,free_heap_bytes}`
  - `heartbeat`：每 30 s 发布，字段同 status 不含 online；可选 `weight_g`（HX711 有样本且已标定）、`tds_ppm`（ADS1115 读取成功，按 DFRobot 曲线 25°C 参考换算成 ppm）。传感器未接/未就绪/未标定（`scale=1` 默认值）或读失败时省略对应字段，不填假 0。
- LWT：连接时注册 retained `status {"online":false,"reason":"lwt"}`；断线由 broker 代发，后端置离线。
- 重连后自动重发 `hello/status/heartbeat`；`mqttTick()` 在 `loop()` 的 `streamActive` 早退前执行，MJPEG `/stream` 被占用时心跳继续。
- 心跳采样与 HTTP 端点同款：`weight_g` 用 `wait_ready_timeout(300 ms)` + `read_average(3)`，四舍五入且不小于 0；`tds_ppm` 单次读 ADS1115 AIN1 后换算（不做温度补偿）。
- 串口只打印 `mqtt_uri` 和 `mqtt_pass=set|missing`，不打印密码。
- 如需在 `secrets.h` 配 MQTT 凭据本固件并不读取；请通过烧录任务/NVS `prov` 提供。`secrets.h` 仅作 WiFi 兜底。

2026-12-15 实机验证：
- 1.0.1（`bottle-0001`，NVS 来自标准烧录任务）：连接 `ws://192.168.2.165:8080/mqtt` 成功，日志/后端可见 `# mqtt connected device_id=bottle-0001`、`# mqtt start uri=...`；后端 `devices.online=1`、`fw_version=1.0.1`、`ip=192.168.2.174`、`ssid=ChinaUnicom-FADA`、`rssi_dbm=-60~-62`、`uptime_s`、`device_heartbeats` 每约 30 s 新增一条，事件出现「设备上线」。
- 1.0.2（同板只刷 app 分区 `0x10000` 保留 NVS，Flash 22.9% / RAM 23.5%）：心跳实际携带 `weight_g=0`、`tds_ppm=106`（干探头漂移 78–225）→ 后端 `devices.fw_version=1.0.2`、`weight_g=0`、`tds_ppm` 随心跳更新，`device_heartbeats` 与 `water_readings(source=heartbeat)` 落库。恢复 `hx711` 标定前曾上报 `weight_g=414223`（未标定原始计数），已在固件 1.0.2 加 `scale=1` 未标定省略保护；恢复 `?scale=401.39&tare=1` 后 `/weight` 读 0.2 g。

### 命令/提醒订阅（固件 1.0.3 起；实测 2026-12-15）

连接成功后固件订阅（client_id 仍需 = `device_id`）：

- `command`：`posture_check` → 抓一帧 JPEG，POST 到 Mac 推理服务 `POST http://<api_base host>:8090/infer`（NVS `prov/posture_url` 可覆盖完整 URL），把服务返回的 `result/score/confidence` 回 `command/result`；若 `result != "none"` 还把同一帧 multipart 上传到 `<api_base>/api/v1/app/posture/snapshot`（`record_id` = 请求 `request_id`），并回带 `record_id` 供后端关联 `frame_id`。`measure_water` → 读当前 TDS 回 `{"ppm":N}`。其他类型回 `unsupported_command`。
- `reminder/command`：解析 `audio_url`，非静音时先 `playWavUrl` 播后端 WAV（失败回落内置 `playPromptScene` 提示音），再在 `reminder` 回 ack（`event_id/request_id/scene/action/voice_id/reason`）；静音回 `skipped/muted`。
- `settings`：更新 `muted`/`volume`（0–100）。
- `ota/command`：目前只记日志，尚未执行 OTA 拉取/写盘。
- `command/result` 失败时 `ok=false` + `error`（如 `camera_busy`/`camera_unavailable`/`posture_inference_unavailable`/`tds_sensor_unavailable`）。
- 前提：抽查 `posture_check` 需要 Mac 上运行 `tools/posture_lab/posture_service.py --port 8090`（见 `tools/posture_lab/README.md`）；该服务按当前帧直接分类，不带校准基线。
- 实测（`bottle-0001`，固件 1.0.3，Flash 23.4% / RAM 23.5%）：`POST /api/v1/app/posture/check` 无人时约 1.5–3 s 返回 HTTP 200 `{"record":null}`；`POST /api/v1/app/water/measure` 返回当前 ppm；模拟 slouch 时（临时 mock 服务）完整走通快照上传→`posture_records`→App frame→后端下发 `reminder/command`（预置 WAV `08abc4b2...`）→串口 `# mqtt reminder ... -> spoken`、`reminder_events` `spoken`。测试完已删 mock 记录与快照，恢复真实 `posture_service.py` 并复测 3 次 `{"record":null}`。注意：曾出现一次 `posture_check` 固件侧短暂失败（后端 12 s 超时），板子 HTTP `/jpg` 也偶发截断；随后均恢复正常，未定位，若复现先看串口 `# posture infer failed ... status=...`。

### 称重喝水判定（固件 1.0.4 起；实测 2026-12-15）

- `loop()` 的 `weightDrinkTick()` 在 MQTT 已连接且 HX711 已标定时每 1 s 采一次重量（`hxLock` 互斥保护，`/weight`、心跳和判定共用），沿用 bridge `--drink-on-scale` 规则：连续 3 s 稳定在 ±5 g 内算稳定；相对基线稳定下降 ≥15 g 发 `.../drink {"kind":"drank","amount_ml":N}`，稳定上升 ≥15 g 发 `{"kind":"refill","amount_ml":N}`，小幅变化只更新基线。无端起/放回语义（本机实际用法是在秤上直接喝/倒）；数据 `event_id` 为固件生成的 UUID，`away_minutes=0`。
- 每次稳定重量变化（与上次上报差 ≥3 g）会立即发一次 heartbeat，再发 `drink` 事件（同一连接顺序保证后端 app state 先拿到新 `weight_g`），App「台面重量/今日喝水」无需等 30 s 心跳；`/weight?tare=1` 或 `?scale=` 会设置 `drinkRebaseline`，校准/归零后 3 s 重建基线，不会误报喝水。
- 实测（1.0.4，Flash 23.4% / RAM 23.5%）：上板启动串口 `# drink baseline 86.8 g` → 立即 `# mqtt heartbeat weight=87 tds=128`（无需等 30 s），`devices.fw_version=1.0.4`、`weight_g=87`，`drink_events=0`。用临时模拟重量序列（87→62→92 g，仅替换读数函数，测完恢复源码并重刷）验证：`# drink drank 25 ml (87.0 -> 62.0 g)` → `# mqtt drink drank amount=25`、`# drink refill 30 ml (62.0 -> 92.0 g)` → `# mqtt drink refill amount=30`，后端 `drink_events` 两条 id 1/2（已删除测试行并恢复真实固件）。真实物理增减 ≥15 g 的喝水事件待用户操作复验。
- 未实现：App 设备页「空杯归零 / 砝码校准」目前仍是本地假实现（`DeviceNotifier.zero/calibrate` 仅延迟改 UI），固件 `/weight?tare=1` / `?scale=` 已可用，但还没有 App→后端→设备命令链路。

### 空杯归零 / 砝码校准命令（固件 1.0.5 起；2026-12-15 实测，App 已接通）

- MQTT `command` 新增：
  - `tare_weight`：取当前 HX711 raw 写入 `hx711/offset`（NVS），`drinkRebaseline=true`，先补发 heartbeat 再回 `command/result ok=true data={"weight_g":0,"offset":<long>}`；失败 `scale_not_ready`。
  - `calibrate_weight`（带 `known_g`，10–5000 g）：按 `scale=(raw-offset)/known_g` 写 `hx711/scale`，`drinkRebaseline=true`，先补发 heartbeat 再回 `data={"weight_g":<实测>,"scale":<float>,"offset":<long>}`；错误 `invalid_known_weight` / `scale_not_ready` / `scale_invalid_weight`。新 scale 必须落在 10–100000 counts/g，空托盘/未归零产生的小 raw 差会被拒绝并提示先空杯归零。
- HTTP `/weight` 新增 `?offset=<long>` 调试参数（配合 `?scale=` 可恢复标定；带 offset/scale 变更也会设 `drinkRebaseline`）。
- 实测（1.0.5，Flash 23.4% / RAM 23.5%）：
  - App `POST /api/v1/app/weight/tare` → 200 `{"ok":true,"weight_g":0,"scale":null,"offset":415152}`（1.6 s），`/weight` 读 0.1 g，心跳/DB `weight_g=0`。
  - 用 `?offset=` 模拟 200 g 负载（`raw-80278`）后 `POST /api/v1/app/weight/calibrate {"known_g":200}` → 200 `{"ok":true,"weight_g":200,"scale":401.4,"offset":335061}`（2.1 s），心跳/DB 变 200；随后 `?offset=415152&scale=401.39` 恢复到空载 0.4 g、DB 0 g。
  - 空托盘调用 `calibrate_weight 200`：最初因 `delta≈112 counts / 200 = 0.56 counts/g` 被接受（bug），已把下限从 `0.1` 提到 `10.0`；复测返回 HTTP 502 `校准失败：托盘重量异常，请先空杯归零再放砝码`，标定/weight 不变。
  - 真机物理验证（1.0.4 起）：23:50 用户拿走约 85 g 杯子 → `drink_events` id1 `drank 85 ml`，App 首页显示 1 次/85 ml；23:59 放上约 202 g 重物 → id2 `refill 201 ml`，App 喝水记录显示「加水 不计」。测完模拟 offset 已恢复，未留测试事件。
- App 改动：`SmartBottleRepository` 新增 `tareWeight()/calibrateWeight(knownG)`，`DeviceNotifier.zero()/calibrate()` 调真实 API（失败 toast 显示后端 detail），设备页「砝码校准」弹窗可输入砝码克数（默认 200，校验 10–5000）；iOS 模拟器与小米 15 APK 已重装。

## WiFi 凭证

**正常路径是 BLE 配网**：App 绑定设备后搜索 `SB-S3-XXXX`，把 SSID/密码写到
NVS（namespace `wifi`，键 `ssid`/`pass`），板子重启后连接。协议、App 流程和
验证状态见 [docs/device-management/provisioning.md](../../../../docs/device-management/provisioning.md)。
固件启动时 **NVS 优先**；只有 NVS 为空才读 `secrets.h`。

`secrets.h` 是原型板的出厂兜底（已 gitignore，**不要提交、不要贴日志**），放在
**工程根目录**（与 `sketch.ino` 同级，和 `desk-dock-s3` 一致；`platformio.ini` 里
`-I${PROJECT_DIR}` 负责让它被 `__has_include` 看见——缺这个 flag 时根目录的
`secrets.h` 会被静默跳过，ELF 里查不到 SSID）：

```bash
cp ../desk-dock-s3/secrets.h.example secrets.h
```

然后**必须改**：

- `WIFI_SSID` / `WIFI_PASSWORD` → 你 Mac 当前所在的 **2.4 GHz** 网络（板子不支持 5 GHz）。
- **删掉 `#define WIFI_CHANNEL 6`** —— 那是 Wokwi-GUEST 的固定信道，家用 AP 给错信道会连不上。
- `MQTT_URI` / `MQTT_USER` / `MQTT_PASSWORD` / `DEVICE_ID` 本固件不从 `secrets.h` 读取，保持占位即可；MQTT 使用 NVS `prov`（烧录任务写入）。

macOS 已保存过的网络可以直接取密码（不会打印到终端；系统可能弹钥匙串授权框，点允许）：

```bash
security find-generic-password -s AirPort -a "<SSID>" -w > /tmp/.wp   # 用完立刻删
```

1.0.9 候选版在缺少凭证或连接超时时关闭 WiFi，等待 BLE 配网，取消额外的热点扫描。需要独立调试热点时可显式编译 ENABLE_DIAGNOSTIC_SOFTAP=1。已保存凭证时仍会自动尝试连接，连接后允许 WiFi 休眠。此策略不能消除无线电启动的瞬时电流。

> 不能只是“跳过 Wi-Fi 直接起 HTTP”：`httpd_start()` 内部会 `socket()`，lwIP 未初始化时断言崩溃（实测 `assert failed: xQueueSemaphoreTake queue.c:1709 (( pxQueue ))`，栈在 `httpd_server_init` → `lwip_socket` → `sys_mutex_lock`）。`WiFi.mode(...)` 才会触发 `esp_netif_init()`，所以没凭证也必须先 `WiFi.mode(WIFI_STA)` 或 `WiFi.mode(WIFI_AP)`。

## 编译

`sketch.ino` 是唯一源码；`src/` 由 `build.sh` 生成且被 gitignore（PlatformIO 只认 `src/main.cpp`）。本机没有 `pio` 时：

```bash
cd tools/hardware_lab/firmware/smart-bottle-s3
mkdir -p src && cp sketch.ino src/main.cpp
cd /Users/baymax/Code/smart-bottle
uvx --from platformio pio run -d tools/hardware_lab/firmware/smart-bottle-s3 -e smart-bottle-s3
```

产物：`.pio/build/smart-bottle-s3/{bootloader,partitions,firmware}.bin`。

`platformio.ini` 的关键点：

- `board_upload.flash_size = 16MB` + `board_build.partitions = default_16MB.csv`
- `board_build.memory_type = qio_opi`（N16R8 的八线 PSRAM；若串口 `psram: size=0`
  依次改 `4d_systems_esp32s3_gen4_r8n16` 板 → `qio_qspi` → 放弃 PSRAM）
- `-DBOARD_HAS_PSRAM`（缺了 `esp32-hal-psram.h` 会把 `CONFIG_SPIRAM` 抹掉）
- `-DARDUINO_USB_CDC_ON_BOOT=1`（板上没有 CP210x/CH34x，不开 USB 串口是哑的）
- `lib_deps = bogde/HX711@^0.7.5`（称重）；`esp32-camera` 与 `esp_http_server` 由 framework 预编译提供

## 烧录

**先备份 16 MB**（覆盖 bootloader/分区表/整个 app 区，备份是唯一退路）：

```bash
ESPTOOL=~/.platformio/packages/tool-esptool/esptool
# 手动进下载模式：按住 BOOT(GPIO0) -> 点一下 RST -> 松开 BOOT
ls /dev/cu.usbmodem*                     # ROM 下载模式会重新枚举，端口名会变
PORT=<新的 /dev/cu.usbmodem*>

$ESPTOOL --chip esp32s3 -p $PORT -b 460800 --before no-reset flash-id
# 必须报 Detected flash size: 16MB
$ESPTOOL --chip esp32s3 -p $PORT -b 460800 \
  --before no-reset --after no-reset \
  read-flash 0 0x1000000 ~/smart-bottle-s3-backup-$(date +%Y%m%d).bin
# 文件应正好 16777216 字节；记下 shasum -a 256；不要放进仓库
```

备份完芯片还停在下载模式，直接烧（**一次调用写四个镜像**；拆开会复位到还没生效的 app）：

```bash
B=tools/hardware_lab/firmware/smart-bottle-s3/.pio/build/smart-bottle-s3
BOOT_APP0=~/.platformio/packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin
$ESPTOOL --chip esp32s3 -p $PORT -b 460800 \
  --before no-reset --after watchdog-reset \
  write-flash -z --flash-mode dio --flash-freq 80m --flash-size 16MB \
  0x0 $B/bootloader.bin 0x8000 $B/partitions.bin 0xe000 $BOOT_APP0 0x10000 $B/firmware.bin
```

> **USB-Serial-JTAG 的复位坑（2026-12-12 实测）**：`--after hard-reset` 只打印
> `Hard resetting via RTS pin...`，芯片实际仍停在下载模式（下次连接报
> `Stub flasher is already running`，app 不运行）。改用 `--after watchdog-reset`
> 才会真正重启进 app；esptool v5.4.0 没有 `--after usb-reset` 这个值（只有
> `--before usb-reset`）。

回 MicroPython 用备份：`$ESPTOOL --chip esp32s3 -p $PORT --before no-reset --after watchdog-reset write-flash 0 <backup>.bin`（同样先手动 BOOT）。

## 运行

串口（`serial.tools.miniterm <port> 115200`）正常启动长这样：

```
# cam boot
psram: found=1 size=8388608
# cam init rc=0 (ESP_OK) size=640x480
sensor: pid=0x26 ver=0x42 midh=0x7f midl=0xa2 addr=0x30
# wifi sta ip=192.168.x.x rssi=-54
# http ready http://192.168.x.x/
JPEG: 640x480 len=25341 seq=1
```

验出图：

```bash
curl -s -o /tmp/s3cam.jpg http://<ip>/jpg && file /tmp/s3cam.jpg   # JPEG image data, 640x480
curl -s http://<ip>/status
```

## 接到 App

```bash
cd tools/posture_lab
.venv/bin/python posture_lab.py \
  --stream-url "http://<ip>/stream" \
  --no-window --max-seconds 1800 \
  --auto-calibrate-seconds 5 --auto-rounds 20 \
  --subject S01 --distance 60 --lighting office

# 另一个终端
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 \
  --format posture-events \
  --source file:../posture_lab/data/events/<session>.jsonl --follow \
  --presence --synthesize-hello --hold
```

- `--stream-url` 先试 `cv2.VideoCapture(..., CAP_FFMPEG)`；打不开就自动退化为
  轮询 `<ip>/jpg`（`JpegPollerSource`）。真板实测 `/stream` 能被 OpenCV 打开
  （640×480，5 s 读到 69 帧 ≈14 fps），`curl /stream` 6 s 拿到 65 个 JPEG 分片。
- `--auto-rounds N`：无人值守时每 N 秒自动抓一轮（5 帧多数票），
  抓满就把该轮不带 GT 落盘并发 `round_captured`；bridge 认这个事件。
- bridge 必须带 `--presence`，`posture-events` 格式默认 `presence=False`。
- `--follow` 下 `--hold` 永远到不了（file tail 是死循环），所以 bridge 有自己的
  心跳线程（`--format posture-events` 或 `--hold` 时启动），否则后端 90 s 后判离线、
  App「抽查」会 409。

App 端：后台设备详情拿 `s3cam-posture-01` 绑定码 → App 登录后绑定
→「坐姿记录」页应有 upright/score 与每轮记录。

## 排障

| 现象 | 处理 |
| --- | --- |
| 串口完全没输出 | `-DARDUINO_USB_CDC_ON_BOOT=1` 没生效；`ls /dev/cu.*` 换端口 |
| `psram: found=0 size=0` | `memory_type` 不对，按上面兜底顺序换 |
| `# cam init rc=0x20001` | `ESP_ERR_CAMERA_NOT_DETECTED`：FPC 没压到底 / 3V3 不足 |
| `# cam init rc=0x101` | `ESP_ERR_NO_MEM`：无 PSRAM 时降 QVGA + `fb_count=1`（固件已自动降） |
| 反复重启 | OV2640 ~150 mA + WiFi 峰值；换有源 HUB 或 5V 脚单独供电 |
| `/jpg` 连不上 | Mac 和板子不在同一网段；确认是 2.4 GHz |
| `/tds` 返回 `ads1115_read_failed` | SDA=GPIO21 / SCL=GPIO38 是否接反、ADDR 是否接 GND（0x48）、ADS1115 VDD 是否有 3.3V；启动串口应出现 `# i2c device 0x48` |
| `/tds` 的 `mv` 不动 | 探头是否插在 TDS 板的 2Pin 座（不是 T1）；探头是否入水；TDS VCC 是否 5V |
