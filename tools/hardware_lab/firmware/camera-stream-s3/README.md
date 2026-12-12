# camera-stream-s3 · OV2640 over WiFi for Mac-side posture inference

真板：**ESP32-S3-N16R8-CAM**（16 MB flash / 8 MB PSRAM），OV2640 排线已插。

这块板只做一件事：把摄像头画面变成 HTTP JPEG，另带一个 I2S 测试音端点（`/tone`）用来验证 MAX98357A。**坐姿识别跑在 Mac 上**
（`tools/posture_lab`，MediaPipe PoseLandmarker），识别结果经
`sb-sim bridge --format posture-events` 上云，最后到 App。

不做 S3 端侧推理；不接任何 dock 外设（引脚被摄像头占满，二者二选一）。

## 端点

| 路径 | 内容 |
| --- | --- |
| `/jpg` | 单帧 `image/jpeg`（640×480；无 PSRAM 时 320×240） |
| `/stream` | `multipart/x-mixed-replace` MJPEG，`tools/posture_lab` 读这个 |
| `/status` | `{"wifi","rssi","psram","frames","fps"}` |
| `/tone` | 播放 1 kHz / 1 s I2S 测试音，返回 `{"tone":1000,"ms":1000,"ok":true}` |
| `/play` | `?scene=drink\|posture&volume=0-100`，播放提醒场景提示音 |
| `/playurl` | `?url=http://...&volume=0-100`，从 HTTP 拉取 16-bit PCM WAV 并流式播放 |
| `/` | 一行纯文本说明 |

**音频专用端口 81**：`/tone`、`/play`、`/playurl` 同时注册在第二个 `httpd` 实例的 **81 口**。板子每个 httpd 实例单客户端——posture_lab 占着 80 口 `/stream` 时，80 口 `/playurl` 会排队超时；81 口有独立任务与 socket，实测 `/stream` 保持连接时 `:81/play` 0.71 s 返回、`:81/playurl` 2.2 s 播完 2.28 s 的 `posture.wav` 并返回 `{"ok":true}`，同时 80 口 `/play` 超时（http=000）。`sb-sim bridge --audio-url http://<ip>:81`。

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

## WiFi 凭证

`secrets.h`（已 gitignore，**不要提交、不要贴日志**），放在**工程根目录**（与 `sketch.ino` 同级，和 `desk-dock-s3` 一致；`platformio.ini` 里 `-I${PROJECT_DIR}` 负责让它被 `__has_include` 看见——缺这个 flag 时根目录的 `secrets.h` 会被静默跳过，ELF 里查不到 SSID）：

```bash
cp ../desk-dock-s3/secrets.h.example secrets.h
```

然后**必须改**：

- `WIFI_SSID` / `WIFI_PASSWORD` → 你 Mac 当前所在的 **2.4 GHz** 网络（板子不支持 5 GHz）。
- **删掉 `#define WIFI_CHANNEL 6`** —— 那是 Wokwi-GUEST 的固定信道，家用 AP 给错信道会连不上。
- `MQTT_URI` / `MQTT_USER` / `MQTT_PASSWORD` / `DEVICE_ID` 本固件不用，保持占位即可。

macOS 已保存过的网络可以直接取密码（不会打印到终端；系统可能弹钥匙串授权框，点允许）：

```bash
security find-generic-password -s AirPort -a "<SSID>" -w > /tmp/.wp   # 用完立刻删
```

没有 `secrets.h`（或 STA 连不上）时固件**降级为本机 SoftAP**：SSID `s3cam-posture`、密码 `posture1234`、板子 IP `192.168.4.1`。串口会先打 `# wifi skipped (no secrets.h), using softAP`，再打印板子扫到的 2.4 GHz 网络（`# wifi scan: N networks` + SSID/信道/RSSI）。只验摄像头、或者不知道家里 Wi-Fi 密码时，让 Mac 直接连这个热点即可。

> 不能只是“跳过 Wi-Fi 直接起 HTTP”：`httpd_start()` 内部会 `socket()`，lwIP 未初始化时断言崩溃（实测 `assert failed: xQueueSemaphoreTake queue.c:1709 (( pxQueue ))`，栈在 `httpd_server_init` → `lwip_socket` → `sys_mutex_lock`）。`WiFi.mode(...)` 才会触发 `esp_netif_init()`，所以没凭证也必须先 `WiFi.mode(WIFI_STA)` 或 `WiFi.mode(WIFI_AP)`。

## 编译

`sketch.ino` 是唯一源码；`src/` 由 `build.sh` 生成且被 gitignore（PlatformIO 只认 `src/main.cpp`）。本机没有 `pio` 时：

```bash
cd tools/hardware_lab/firmware/camera-stream-s3
mkdir -p src && cp sketch.ino src/main.cpp
cd /Users/baymax/Code/smart-bottle
uvx --from platformio pio run -d tools/hardware_lab/firmware/camera-stream-s3 -e camera-stream-s3
```

产物：`.pio/build/camera-stream-s3/{bootloader,partitions,firmware}.bin`。

`platformio.ini` 的关键点：

- `board_upload.flash_size = 16MB` + `board_build.partitions = default_16MB.csv`
- `board_build.memory_type = qio_opi`（N16R8 的八线 PSRAM；若串口 `psram: size=0`
  依次改 `4d_systems_esp32s3_gen4_r8n16` 板 → `qio_qspi` → 放弃 PSRAM）
- `-DBOARD_HAS_PSRAM`（缺了 `esp32-hal-psram.h` 会把 `CONFIG_SPIRAM` 抹掉）
- `-DARDUINO_USB_CDC_ON_BOOT=1`（板上没有 CP210x/CH34x，不开 USB 串口是哑的）
- 无 `lib_deps`：`esp32-camera` 与 `esp_http_server` 由 framework 预编译提供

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
B=tools/hardware_lab/firmware/camera-stream-s3/.pio/build/camera-stream-s3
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

App 端：后台设备详情拿 `s3cam-posture-01` 绑定码 → App `USE_MOCK=false` 登录后绑定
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
