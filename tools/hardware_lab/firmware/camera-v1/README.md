# camera-v1 · 独立摄像头板固件（ESP32-S3-N16R8 CAM V2）

> 固件 **1.0.0** · 阶段 1。从 `smart-bottle-s3` 1.0.9（HEAD `492ea0b`）的相机 / WiFi / BLE / MQTT 代码精简派生：
> **只做取帧 + 联网 + 身份上报**，不含称重、水质、I²S/音频、提醒、坐姿推理或 MQTT 命令处理。
> 设计约定见 [separate-camera.md](../../../../docs/design/separate-camera.md) 第 4 节。

摄像头是独立的 `Device`（`hardware_model = camera-v1`）：有自己的 `device_id`、一机一密、激活 token、IP/MAC/固件版本与后续 OTA 目标；阶段 1 由管理端人工关联到水杯主设备。App 端暂未接入 `SB-CAM-*` 配网流程。

文件：`sketch.ino`（唯一源码）、`platformio.ini`、`build.sh`、`README.md`、`.gitignore`；`src/`（`build.sh` 生成的 `main.cpp`）与 `.pio/` 均由 git 忽略，不要提交。

## 1. 硬件与引脚（假设，待实物核对）

| 项 | 阶段 1 假设 | 说明 |
| --- | --- | --- |
| 板卡 | ESP32-S3-N16R8-CAM V2 | 16 MB flash、8 MB 八线 OPI PSRAM（`qio_opi`） |
| 传感器 | OV3660 **或** OV2640 | `esp32-camera` 自动探测；framework sdkconfig 已启用 `CONFIG_OV2640_SUPPORT=y` / `CONFIG_OV3660_SUPPORT=y` |
| 输出 | 有 PSRAM：VGA 640×480 JPEG，`fb_count=2`、`CAMERA_GRAB_LATEST`；无 PSRAM 兜底：QVGA 320×240，`fb_count=1`、DRAM | `jpeg_quality = 12`，`PIXFORMAT_JPEG` |
| 供电 | 摄像头板独立供电，与主控共地 | OV3660 峰值电流比 OV2640 高；FPC 必须压紧、3V3 要稳 |
| PSRAM 配置 | `board_build.memory_type = qio_opi` + `-DBOARD_HAS_PSRAM` | 启动日志应为 `psram: found=1 size=8388608` |

### 摄像头引脚：沿用旧板 ESP32-S3-EYE 映射（**假设，未在新板实测**）

以下默认值来自旧一体板实测（`CAMERA_MODEL_ESP32S3_EYE`），**新摄像头板的实际排线/引脚尚未核对**，是当前固件最大的硬件假设：

| 信号 | GPIO | | 信号 | GPIO |
| --- | --- | --- | --- | --- |
| XCLK | 15 | | D0 | 11 |
| SIOD (SDA) | 4 | | D1 | 9 |
| SIOC (SCL) | 5 | | D2 | 8 |
| VSYNC | 6 | | D3 | 10 |
| HREF | 7 | | D4 | 12 |
| PCLK | 13 | | D5 | 18 |
| PWDN | -1（假设未接） | | D6 | 17 |
| RESET | -1（假设未接） | | D7 | 16 |

**适配方法（只改 `camera-v1`，不动其它固件）：**

1. 对照新板原理图/丝印/FPC 接线核对上表；若 PWDN、RESET 接到了 GPIO，把 `-1` 改成实际引脚。
2. 改 `sketch.ino` 顶部 `PIN_*` 默认值；或不动源码，在 `platformio.ini` 的 `build_flags` 追加覆盖，例如
   `-DPIN_XCLK=15 -DPIN_SIOD=4 -DPIN_SIOC=5 -DPIN_VSYNC=6 -DPIN_HREF=7 -DPIN_PCLK=13 -DPIN_D0=11 ... -DPIN_PWDN=-1 -DPIN_RESET=-1`。
   每个 `PIN_*` 都有 `#ifndef` 保护，`-D` 生效。
3. 方向：默认 `CAMERA_VFLIP=1`（旧 EYE 模组倒装）。新板若画面上下颠倒/已正立，用 `-DCAMERA_VFLIP=0/1` 切换。
4. XCLK 默认 20 MHz（旧板 SCCB 只在 ≥2 MHz 应答）；若探测不到，先查排线/3V3/引脚，再试 `-DCAMERA_XCLK_HZ=10000000`。
5. 重新编译烧录，串口看 `# cam init rc=0 (ESP_OK) sensor=ov3660|ov2640 ...`、`sensor: pid=0x...`，再看 `GET /status` 的 `camera_ready` / `sensor` 与 `GET /jpg` 是否返回 JPEG。

### 摄像头失败不阻断联网

`esp_camera_init()` 失败时只打印 `# cam init rc=0x...`，`camera_ready=false`，继续激活、MQTT 和 BLE 配网；`/status` 正常可读（`camera_ready:false`、`sensor:"none"`），`/jpg`、`/stream` 返回 HTTP 503 `{"error":"camera_unavailable"}`。运行时不会重试初始化，修好硬件后需重启。

本固件不初始化 I2C / HX711 / I2S，GPIO4–18 只给摄像头使用；不再有旧板的称重/水质/功放接线逻辑。

## 2. HTTP 端点（80 口）

| 路径 | 行为 |
| --- | --- |
| `/` | 一行纯文本端点说明 |
| `/jpg` | 单帧 `image/jpeg`（有 PSRAM 时 640×480）。`Cache-Control: no-store`、`Connection: close`、CORS `*`。摄像头未初始化 → **503** `{"error":"camera_unavailable"}`；已初始化但本次取帧失败 → **503** `{"error":"frame_failed"}`（后端会映射为 `frame_failed`，不会误判为 `camera_unavailable`）。 |
| `/stream` | `multipart/x-mixed-replace;boundary=...` MJPEG（boundary 与旧固件一致），供 `tools/posture_lab` 或浏览器读取。摄像头未初始化 → **503** `{"error":"camera_unavailable"}`；客户端断开即结束。 |
| `/status` | JSON 状态，见下。 |

没有 `/weight`、`/tds`、`/tone`、`/play`、`/playurl`、`/config`，也没有旧固件的 81 口第二 HTTP 服务。

`GET /status` 示例（字段顺序即代码输出顺序）：

```json
{"model":"camera-v1","fw_version":"1.0.0","device_id":"camera-0001","chip":"esp32s3","wifi":"192.168.2.180","rssi":-58,"psram":8388608,"camera_ready":true,"sensor":"ov3660","frames":12,"fps":14.2,"uptime_s":123,"mac":"AA:BB:CC:DD:EE:FF"}
```

| 字段 | 含义 |
| --- | --- |
| `model` / `fw_version` / `device_id` / `chip` | `camera-v1`、`1.0.0`、NVS `prov/device_id`（未写入时为空串）、`esp32s3` |
| `wifi` | **站点的 IP 字符串**（沿用旧固件的字段语义，App 探测以字符串比较；未连接时为空串） |
| `rssi` | WiFi RSSI（dBm）；未连接时为 0 |
| `psram` | PSRAM 字节数（`esp_psram_get_size()`，无 PSRAM 为 0） |
| `camera_ready` | 摄像头初始化是否成功 |
| `sensor` | `ov3660` / `ov2640` / `ov5640` / `unknown` / `none`（未就绪） |
| `frames` | 通过 HTTP 成功送出的帧数（`/jpg` 每次 +1，`/stream` 每帧 +1；不含 loop 的 3 s 巡检抓帧） |
| `fps` | 最近一次 `/stream` 的帧间隔换算值；从未推流时为 `0.0` |
| `uptime_s` / `mac` | 开机秒数；WiFi STA MAC（`AA:BB:CC:DD:EE:FF`） |

> **单客户端限制**：本固件只有一个 `esp_http_server` 实例/任务。`/stream` 的 handler 会一直占用它直到客户端断开，期间 `/jpg`、`/status` 会排队等待。后端实时画面走 `/jpg`（短请求，不占用流）；调试 `/stream` 时不要同时依赖 `/status`。

## 3. NVS、WiFi 与 BLE 配网

| NVS namespace | 键 | 读/写 | 说明 |
| --- | --- | --- | --- |
| `wifi` | `ssid`、`pass` | 固件读 + BLE 写 | 工厂烧录任务预写，或 BLE 配网写入 |
| `prov` | `device_id`、`mqtt_uri`、`mqtt_user`、`mqtt_pass`、`api_base`、`activation` | 固件只读 | 烧录任务写入的一机一密身份；固件不写不改 |

- 以上字段由 `tools/provision` 写入（`common.nvs_rows()`；`flash_device.py --mode full` 或 `--mode nvs`）。`prov` 在固件里用只读方式打开。
- **不再读取 `secrets.h`**（与旧固件不同）：NVS 是 WiFi 凭证的唯一来源，避免编译期残留 SSID 覆盖已下发配置。
- **整片烧录会擦除 NVS**（`0x9000–0xE000`，含 `wifi`/`prov`），重新烧录需重新下发任务；只刷 app（`--mode app`）保留 NVS。
- 启动流程：
  1. 读 NVS `wifi`；有凭证 → `WiFi.mode(WIFI_STA)` 并连接（最多 40 × 250 ms = 10 s）。
  2. 连上 → 启动激活任务、MQTT、80 口 HTTP；**BLE 不启动**（避免 BT/WiFi 共存导致取帧卡顿）。
  3. 无凭证或 10 s 关联超时 → `WiFi.mode(WIFI_OFF)`、不启动 HTTP；启动 BLE 配网（`SB-CAM-XXXX`），等待配网。
  4. BLE 写入 WiFi 后约 1.2 s 重启，重启走 STA 路径。
- 运行时 WiFi 掉线：Arduino-ESP32 自动重连，`loop()` 里 `wifiTick()` 每 10 s 兜底 `WiFi.reconnect()`；MQTT 自动重连，重连后重发 `hello/status/heartbeat`。
- **在线时没有 BLE 触发入口**（已去掉旧固件的 `/config?ble=1`）。要在线改 WiFi：整片重烧任务 / 让设备在启动时连不上 AP（拔掉或换 AP）再上电进 BLE / 手机手动写入。`RESET` 只清 `wifi`，不动 `prov`。
- `WIFI_CHANNEL` 可选宏仍保留（`-DWIFI_CHANNEL=6`），默认不指定信道。

### BLE 配网协议（与旧固件同一组 UUID；App 暂未接摄像头流程）

| 用途 | UUID | 属性 |
| --- | --- | --- |
| 服务 | `6f2a0001-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | — |
| 写 | `6f2a0002-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | WRITE / WRITE_NR |
| 状态 | `6f2a0003-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | READ / NOTIFY |
| 信息 | `6f2a0004-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | READ |

- 广播名 `SB-CAM-XXXX`，`XXXX` 取 eFuse MAC 低 16 位（即 MAC 后 4 位十六进制，大写）。启动日志 `# ble provisioning ready name=SB-CAM-XXXX`。
- 写入 ASCII 行（可 20 字节分片）：`SSID:<ssid>\nPASS:<password>\n` 后保存到 NVS、状态通知 `saved`、约 1.2 s 后重启；`PING` → `pong`；`RESET` → 清 `wifi/ssid|pass`、通知 `reset`、约 0.8 s 后重启。其它命令 → `error:unknown command`。
- 状态特征值：`idle` / `connected` / `ssid` / `saved` / `pong` / `reset` / `error:ssid empty` / `error:ssid too long` / `error:pass too long` / `error:line too long`。
- 信息特征值 JSON 示例：`{"name":"SB-CAM-1234","model":"camera-v1","fw":"camera-v1","fw_version":"1.0.0","chip":"esp32s3","state":"ble"}`（有 `device_id` 时追加 `"device_id":"..."`；`state` 为 `sta`/`ble`）。
- BLE 只在启动时 WiFi 未连上的情况下运行；在线设备广播不可见属预期。BLE 无配对/加密（沿用旧协议），Demo 阶段接受。

## 4. 激活回调

WiFi 连上后，固件在独立任务（`cam-activate`，栈 8192）里执行：

```
POST {api_base}/api/v1/device/activate
Content-Type: application/json

{"device_id":"<prov/device_id>","activation_token":"<prov/activation>","fw_version":"1.0.0","model":"camera-v1"}
```

- `api_base` 末尾 `/` 自动去掉；HTTP 客户端 8 s 超时，带 `esp_crt_bundle_attach`（支持 https）；失败最多尝试 3 次、间隔 3 s。
- 成功日志 `# activated device_id=... model=camera-v1 status=200`；失败只打 `err`/`status`，**不阻断 HTTP 与 MQTT**（沿用旧固件行为）。
- 串口只打印 `device_id`、`api_base`、`mqtt_uri` 以及 `token=set|missing`、`mqtt_pass=set|missing`，不打印 token/密码。

## 5. MQTT 上报

- 连接：`prov/mqtt_uri`（支持 `ws://host:8080/mqtt` 与 `mqtt://host:1883`），`client_id = device_id`，username = `mqtt_user`（为空时回退 `device_id`），password = `mqtt_pass`；keepalive 30 s、重连 5 s、输出缓冲 1024 B。缺 `device_id`/`mqtt_uri`/`mqtt_pass` 时跳过并打印 `# mqtt skipped (wifi=..)`。
- **`client_id` 必须等于 `device_id`**（broker ACL 按 `smartbottle/v1/devices/<device_id>/#` 限制）。同一 `device_id` 不要同时跑 `sb-sim bridge`，否则互踢。
- 发布前缀 `smartbottle/v1/devices/<device_id>/`：

| 主题 | 时机 | retained |
| --- | --- | --- |
| `hello` | 每次 MQTT (重)连后 | 否 |
| `status` | 每次 MQTT (重)连后（`online:true`） | **是** |
| `heartbeat` | 每次 (重)连后立即 1 次，之后每 30 s | 否 |
| `status`（LWT） | 连接异常断开时由 broker 代发 | **是** |

- LWT：`{"v":1,"device_id":"<id>","online":false,"reason":"lwt"}`。
- 负载示例：

```json
// hello（每次连接后；含网络字段，便于只订阅 hello 的调试工具）
{"v":1,"type":"hello","device_id":"camera-0001","model":"camera-v1","fw_version":"1.0.0","chip":"esp32s3","mac":"AA:BB:CC:DD:EE:FF","ip":"192.168.2.180","ssid":"home-2g","rssi_dbm":-58}

// status（retained）
{"v":1,"type":"status","device_id":"camera-0001","online":true,"model":"camera-v1","fw_version":"1.0.0","chip":"esp32s3","mac":"AA:BB:CC:DD:EE:FF","rssi_dbm":-58,"ip":"192.168.2.180","ssid":"home-2g","uptime_s":123,"free_heap_bytes":123456}

// heartbeat（每 30 s；无 online）
{"v":1,"type":"heartbeat","device_id":"camera-0001","model":"camera-v1","fw_version":"1.0.0","chip":"esp32s3","mac":"AA:BB:CC:DD:EE:FF","rssi_dbm":-58,"ip":"192.168.2.180","ssid":"home-2g","uptime_s":153,"free_heap_bytes":123456}
```

- 上报字段：`ip`、`ssid`、`rssi_dbm`、`mac`、`fw_version`、`chip`（以及 `model`、`uptime_s`、`free_heap_bytes`；`status` 另有 `online`、`type`）。后端忽略未知字段；`hello` 落 `mac/chip/model/fw_version`，`status`/`heartbeat` 落 `ip_address/ssid/rssi_dbm/fw_version` 等。
- `mqttTick()` 在 `loop()` 的「摄像头未就绪」与「`/stream` 占用」早退之前执行，因此推流期间心跳照常；拍照/推流不会阻塞 MQTT 心跳。
- **不订阅任何主题**：没有 `command`、`reminder/command`、`settings`、`ota/command` 处理，也没有 `weight_g`/`tds_ppm` 等传感器字段。
- 无 `ts` 字段（设备无 NTP；后端按接收时间落库）。

## 6. 编译

```bash
cd tools/hardware_lab/firmware/camera-v1
./build.sh                 # 复制 sketch.ino -> src/main.cpp，再 pio run -e camera-v1
# 等价手写：
mkdir -p src && cp sketch.ino src/main.cpp
pio run -e camera-v1       # 在 camera-v1 目录执行
```

- Windows 本机没有 bash / uvx 时，先手动复制源码，再直接调 pio（本机 pio：`C:\Users\王鱼\AppData\Local\Programs\Python\Python312\Scripts\pio.exe`）：
  `Copy-Item sketch.ino src\main.cpp -Force; & '<pio.exe>' run -e camera-v1`
- `build.sh` 支持 `PIO_BIN` 指定 pio，或在没有 pio 时回退 `uvx --from platformio`（与旧工程一致）。
- 依赖：`platform = espressif32@9.0.0`、`board = esp32-s3-devkitc-1`、`framework = arduino`；`lib_deps` 仅 `h2zero/NimBLE-Arduino@^2.6.0`（实测装到 **2.6.1**）。`esp32-camera`、`esp_http_server`、esp-mqtt 由 framework 预编译提供；**不再有 HX711**。首次构建需联网下载 NimBLE（旧工程 `.pio/libdeps` 里的 2.6.1 也可复用）。
- 关键选项：`board_upload.flash_size = 16MB`、`board_build.partitions = default_16MB.csv`、`board_build.memory_type = qio_opi`、`-DBOARD_HAS_PSRAM`、`-DARDUINO_USB_CDC_ON_BOOT=1`。

**本机实测（2026-12-28，Windows，PlatformIO Core 6.2.0，esp32s3 包 9.0.0 / Arduino-ESP32 4.0.0，工作目录 `camera-v1`）：**

| 项 | 结果 |
| --- | --- |
| 命令 | `pio run -e camera-v1`（`sketch.ino` 已复制为 `src/main.cpp`） |
| 结果 | `SUCCESS`，退出码 0；`src/main.cpp` 0 warning（冷编译约 425 s，增量约 124 s） |
| RAM | **20.9%**（68,480 / 327,680 B） |
| Flash（PIO 统计） | **22.5%**（1,475,704 / 6,553,600 B，app 分区 `0x640000`） |
| `firmware.bin` | **1,488,496 B**，SHA-256 `1AD0E6B8F64C4465C55EBD620F1208B5E8DBADF906C58ECE443A893BC3391D20` |
| 其它产物 | `bootloader.bin` 20,096 B、`partitions.bin` 3,072 B、`firmware.elf` 19,742,468 B |
| 镜像校验 | `esptool --chip esp32s3 image-info`：ESP32-S3，16MB，80m，DIO，6 segments |
| 对比旧固件 | 旧 `smart-bottle-s3` 1.0.9：`firmware.bin` 1,552,336 B（约 23.7% app 分区；旧 README 记录 PIO Flash 23.4–23.5%）；camera-v1 略小，分区余量充足 |

> 产物位于 `.pio/build/camera-v1/{bootloader,partitions,firmware}.bin`（已被 `.gitignore` 忽略，不入库）。
>
> **中文路径的 map 警告（本机环境，不影响构建）**：工程路径含中文（`E:\做个杯子\...`）时，xtensa ld 在 stderr 报
> `cannot open map file E:/.../firmware.map: No such file or directory`，并因此把交叉引用表打到 stdout；但链接退出码为 0、PIO 报 `SUCCESS`，`firmware.elf`/`firmware.bin` 正常生成且 `image-info` 通过。旧工程在本机同样没有 `firmware.map`。该文件只用于调试分析、不参与烧录；需要 map 时请在纯 ASCII 路径（或 macOS/Linux）构建。

## 7. 烧录（manifest）

- 清单：[tools/provision/manifests/camera-v1.json](../../../provision/manifests/camera-v1.json)，`model = camera-v1`、`chip = esp32s3`、`project_dir = tools/hardware_lab/firmware/camera-v1`、`build_cmd = ["bash","build.sh"]`、`default_mode = full`。
- 产物路径 `.pio/build/camera-v1/{bootloader,partitions,firmware}.bin` + framework 的 `boot_app0.bin`；偏移 `0x0` / `0x8000` / `0x9000`（NVS）/ `0xe000`（boot_app0）/ `0x10000`（app）；NVS 大小 `0x5000`、分区表 `default_16MB.csv`、`verification` 为五项全量校验。
- `flash_device.py` 按 `identity.model` 找 manifest；同一 `model` 才允许刷入，**camera-v1 镜像不得刷到主控板，反之亦然**。
- 标准用法（未在本任务执行烧录）：

```bash
python tools/provision/flash_device.py --task-id <task_id> --port <port> --backup /tmp/camera-0001-backup.bin
# 只更新 app（保留 NVS 里的 wifi/prov）：加 --mode app
```

- `full` 模式写入 bootloader/分区表/NVS/boot_app0/app；提供 `--backup <path>` 时先整片备份 16 MB（`backup_bytes = 0x1000000`），未提供则跳过并警告。`--mode app` 保留 NVS；`--mode nvs` 只写 NVS。
- **烧录任务需带 WiFi 凭证**（`wifi_ssid`/`wifi_pass`），`flash_device.py` 会把 `wifi/ssid|pass` 和 `prov/*` 一起写入 NVS；任务未带 WiFi 时，板子上电会停在 BLE 配网等待。
- 清单已通过 `flash_device.py --task-file <mock> --no-report --dry-run` 校验：识别 `model=camera-v1`、`mode=full with_nvs=True`，退出码 0。
- **`boot_app0` 路径注意**：沿用旧 manifest 的 `~/.platformio/packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin` 约定，`common.artifact_paths()` 会用 `expanduser()` 展开。若本机把 PlatformIO 核心放在别处（本机环境变量 `PLATFORMIO_CORE_DIR=F:\platformio`，`C:\Users\王鱼\.platformio` 不存在），`full` 模式构建后的产物存在性检查会在这项失败；烧录前让 `~/.platformio` 可达（如建链接）或按本机包目录临时调整/指定。本次未改 `tools/provision` 其它文件，也未烧录。
- 本固件**未实现真实 OTA 落盘**（不订阅 `ota/command`）；阶段 1 只保证后端按 `model` 下发不串型号。

## 8. 已知限制（阶段 1）

1. **真实 OTA 未实现**：无下载/校验/写盘/重启，也不订阅 `ota/command`。
2. **引脚/方向/PSRAM 配置未在实物核对**：见第 1 节；`CAMERA_VFLIP=1`、XCLK 20 MHz、`qio_opi` 都是沿用旧板/推断。
3. **App 暂不接 `SB-CAM-*` 配网**：正常流程由设备接入任务预写 WiFi；BLE 配网保留给人工/后续阶段使用，且只在启动时 WiFi 未连上的情况下开启。
4. **摄像头初始化失败不重试**：需重启；`/jpg` 返回 503 `camera_unavailable`，`/stream` 同样。
5. **单 HTTP 任务**：`/stream` 会阻塞 `/jpg`、`/status` 直到流断开（后端 live 走 `/jpg`，不受影响）。
6. **无业务能力**：无称重/水质/音频/提醒/坐姿推理/命令处理/第二 HTTP 端口；无 mDNS、无 NTP、无本地 OTA。
7. **无在线 BLE 入口**：在线后 BLE 不广播；路由器在启动时不可用会让板子停在 BLE 等待，需重新配网或重新上电。
8. **BLE 无配对/加密**：沿用旧协议，附近设备可写 WiFi；Demo 阶段可接受。
9. OV3660 的实际成像质量、帧率、功耗与发热尚未在真机测量；目前仅编译与镜像校验通过。
10. 本任务**未烧录、未提交**。

## 9. 真机到货核对清单

- [ ] 串口（`pio device monitor -b 115200`）出现 `# camera-v1 boot fw=1.0.0 model=camera-v1`，`psram: found=1 size=8388608`；若 `found=0`，按 `qio_opi → qio_qspi → 4d_systems_esp32s3_gen4_r8n16 → 放弃 PSRAM` 排查（无 PSRAM 会降为 QVGA 仍可跑）。
- [ ] 核对摄像头引脚与 FPC/3V3；串口 `# cam init rc=0 (ESP_OK) sensor=ov3660|ov2640 ...`、`sensor: pid=0x...`（OV2640 PID `0x26`，OV3660 PID `0x3660`）；`/status` 的 `camera_ready=true`、`sensor` 与实物一致。
- [ ] 画面方向/镜像：`/jpg` 出图正常、非倒置、无花屏；必要时调 `CAMERA_VFLIP` / 引脚。
- [ ] `curl -s -o cam.jpg http://<ip>/jpg && file cam.jpg` 为 JPEG 640×480；`curl http://<ip>/status` 字段齐全（`model=camera-v1`、`device_id`、`camera_ready` 等）；`/stream` 可被 `curl` 或 `tools/posture_lab` 打开。
- [ ] 拔掉/接错摄像头重启后：串口报 `# cam init rc=...`，但 WiFi、激活、MQTT、`/status` 仍工作；`/jpg`、`/stream` 返回 503 `{"error":"camera_unavailable"}`。
- [ ] BLE：无 WiFi 凭证时扫到 `SB-CAM-XXXX`，`XXXX` 与 MAC 后 4 位一致；可写 `SSID:`/`PASS:`，收到 `saved` 后重启并连上 WiFi；`PING`/`RESET` 正常。在线时广播不可见属预期。
- [ ] 工厂任务：`flash_device.py --mode full` 写入 `wifi` + `prov`；重启后日志出现 `# wifi sta ip=...`、`# activated ... status=200`、`# mqtt connected ...`、`# mqtt hello/status/heartbeat sent`，之后每 30 s 一条 heartbeat；断开后后端在 LWT 后显示离线。
- [ ] 后端/管理端：设备 `hardware_model=camera-v1`、`mac`/`fw_version=1.0.0`、`ip_address` 已落库；管理端关联到主设备后，App 实时画面走关联摄像头 IP；App 局域网直连按 `device_id` 命中 `camera-v1`。
- [ ] 用 OV3660 与 OV2640 各验证一次（若手上两种都有）；连续 `/stream` ≥10 分钟，观察掉线/复位/发热与 `fps`、心跳是否持续。
- [ ] 整片重烧后确认 NVS 被清、任务重新下发 WiFi/prov 后恢复；`--mode app` 重烧确认 WiFi/prov 保留。

## 10. 排障

| 现象 | 处理 |
| --- | --- |
| 串口完全没输出 | 确认 `-DARDUINO_USB_CDC_ON_BOOT=1` 生效；换 USB 口/线；Windows 看设备管理器端口；`pio device monitor -b 115200`。 |
| `psram: found=0 size=0` | `board_build.memory_type` 不对：依次试 `qio_qspi`、`4d_systems_esp32s3_gen4_r8n16` 板；无 PSRAM 仍可用（QVGA）。 |
| `# cam init rc=0x20001` | `ESP_ERR_CAMERA_NOT_DETECTED`：FPC 没压到底、3V3 不足、引脚映射不符或 sensor 未接。 |
| `# cam init rc=0x101` | `ESP_ERR_NO_MEM`：PSRAM 未启用时应已自动降 QVGA；检查 PSRAM 配置。 |
| `/jpg` 返回 503 `camera_unavailable` | 看 `/status` 的 `camera_ready`/`sensor` 与启动 `# cam init` 日志；修好硬件后重启（不热重试）。 |
| `/jpg` 返回 503 `frame_failed` | 摄像头曾初始化成功但本次取帧失败；看串口 `JPEG: empty`，查供电/FPC/排线；重试或重启。 |
| `/jpg` 连不上 | 板子与手机/后端不在同一网段；确认 2.4 GHz；`/status` 看 `wifi`（IP）；板子在线前不出 HTTP。 |
| `/status` 里 `model` 不是 `camera-v1` | 可能刷成了旧固件或其它型号镜像；核对 manifest/产物。 |
| BLE 扫不到 `SB-CAM-XXXX` | 设备已连上 WiFi（在线不广播）属预期；确认无 WiFi 凭证/关联失败；或整片重烧让 NVS 为空。 |
| BLE 写入后不连网 | 只支持 2.4 GHz；检查 `/status` 的 `wifi`；串口 `# wifi association timed out`；`RESET` 后重新写。 |
| `# mqtt skipped (wifi=..)` | 看四个标志：WiFi 未连、`device_id`/`mqtt_uri`/`mqtt_pass` 缺失；确认任务带齐 `prov`。 |
| MQTT 连不上 | `mqtt_uri`（`ws://host:8080/mqtt` 或 `mqtt://host:1883`）、`mqtt_user`/`mqtt_pass`、broker ACL 是否允许 `client_id=device_id`；同 `device_id` 的 bridge 会互踢。 |
| 激活失败但设备仍在线 | 预期不阻断；检查 `api_base`、`activation`、后端 `/api/v1/device/activate` 是否可达（8 s 超时、3 次重试）。 |
| 推流时 `/status` 卡住 | 单 HTTP 任务限制：`/stream` 占用期间其它请求排队；改用 `/jpg`（后端 live 即如此）。 |
| 构建报 `cannot open map file ...firmware.map` | 中文路径的环境问题：退出码仍为 0、`firmware.bin` 正常；需要 map 就在纯 ASCII 路径构建。 |

## 11. 与 smart-bottle-s3 1.0.9 的差异

- 删除：HX711/ADS1115/I2C、I2S 音频与 `/tone`、`/play`、`/playurl`、`/weight`、`/tds`、`/config`、81 口第二 HTTP、称重喝水判定与 `drink` 事件、`posture_check`/`measure_water`/tare/calibrate 命令、`reminder` 与 `settings` 订阅、`secrets.h` 兜底、`prov/posture_url`、`/config?ble=1`。
- 保留：相机初始化（同 EYE 引脚假设、VGA JPEG、vflip）、`/jpg`、`/stream`、WiFi STA、BLE 配网（同 UUID）、NVS `wifi`/`prov` 身份、激活回调、MQTT client（同 topic/ACL 约定、30 s 心跳、LWT）。
- 变化：`MODEL=camera-v1`、`FW_VERSION=1.0.0`、`CHIP=esp32s3`；BLE 名 `SB-CAM-XXXX`；`/status` 增加 `chip`、`sensor`、`uptime_s`、`mac`；`hello` 增加 `ip/ssid/rssi_dbm`，`status`/`heartbeat` 增加 `chip`/`mac`；`/jpg` 取帧失败由 500 改为 503 `frame_failed`（便于后端区分）；新增 `wifiTick()` 兜底重连；移除 NimBLE 已废弃的 `svc->start()` 调用。
