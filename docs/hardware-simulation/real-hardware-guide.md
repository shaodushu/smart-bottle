# 真实硬件连接与 bring-up（两块 ESP32-S3）

真实设备不使用自研虚拟聚合；Wokwi 网页只是可视化/固件仿真，真实两块 S3 板分开接线、分开设备 ID、分开验收。
> 单一事实源：`hardware-connection-manifest.yaml`。引脚以原理图/网表/线束图为准，SVG 未给出的针号标 `TBD`，禁止猜。

## 1. 两块 S3 板

| 板 | 设备 ID | model（暂用） | 关键外设 | 固件 |
| --- | --- | --- | --- | --- |
| 桌面基座 S3 | `real-dock-01` | `desk-dock-s3` | HX711 + 应变片、SSD1306、OV2640 FPC、INMP441 + MAX98357A、按键/LED/蜂鸣器 | 现有 `firmware/desk-dock-s3/sketch.ino`；`USE_EMU_INPUTS=0` |
| 瓶底检测 S3 | `real-base-01` | `desk-dock-s3`（复用枚举；靠 ID/name 区分） | ADS1115（TDS AIN1、浊度 AIN2）、DS18B20 | 新增 `firmware/bottle-base-s3`；`USE_ADS1115=1`、`USE_EMU_INPUTS=0` |
| 喝一杯水（`smart-bottle-s3`，本轮实际在用） | `s3cam-posture-01` | `desk-dock-s3` | 只有 OV2640 | `firmware/smart-bottle-s3`（Wi-Fi MJPEG，Mac 端推理） |

**ESP32-S3-N16R8-CAM 实测参数**（2026-12-11，MicroPython 下测得）：

- 16 MB flash（实测 `Detected flash size: 16MB` 的镜像头）、8 MB PSRAM（八线 OPI）、uid `68ee8f4d5210`。
- 摄像头 OV2640：SCCB 地址 0x30，PID 0x26 / VER 0x42 / MIDH 0x7f / MIDL 0xa2。
- **SCCB 只在 XCLK（GPIO15）≥2 MHz 时应答**；1 MHz 失败，2/5/8/10/20/24 MHz 通过。I2C 扫不到摄像头先查这条。
- **摄像头独占 GPIO4–18**：XCLK 15、SIOD 4、SIOC 5、VSYNC 6、HREF 7、PCLK 13、D0–D7 = 11/9/8/10/12/18/17/16。上表 dock/base 的 OLED、HX711、DS18B20、超声、buzzer、button、LED 引脚全部落在这一段内 → **同一块板摄像头与 dock 外设二选一**。唯一例外：HX711 可接空闲的 GPIO1(DT)/GPIO2(SCK)，2026-12-12 已在 `smart-bottle-s3` 实测读取（`/weight`），见下文。
- 板上没有 CP210x/CH34x：用 Arduino 固件必须 `-DARDUINO_USB_CDC_ON_BOOT=1`，否则 USB 线上看不到任何串口输出。

- 不新增 `bottle-base-s3` model：现有 SQLite check constraint 和 Flutter 映射没有迁移工具；用 `desk-dock-s3` 兼容。若必须独立 model，另立迁移任务。
- 现有 `firmware/bottle-base-c3` 标 legacy，不再作为真实 S3 路径。
- 一个 device_id 只能一个 MQTT client；真实板不要和 Wokwi/sb-sim 设备共用 ID。

## 2. 接线图

- 真实基座：[`real-dock-s3-wiring.svg`](real-dock-s3-wiring.svg) / [HTML](real-dock-s3-wiring.html)
- 真实瓶底：[`real-base-s3-wiring.svg`](real-base-s3-wiring.svg) / [HTML](real-base-s3-wiring.html)

**虚拟接线 ≠ 真实接线**：

| 信号 | 虚拟 | 真实 |
| --- | --- | --- |
| TDS/浊度 | dock board GPIO1/2 电位器 | 瓶底 S3 + ADS1115 I2C 0x48（AIN1/AIN2） |
| HX711/DS18B20/HC-SR04 | 固件模拟 | dock S3 实际 GPIO7/8、6、9/10 |
| OLED | SSD1306 part 4/5 | dock S3 I2C 4/5（J4） |
| 相机/音频 | camera/audio 独立 board | dock S3 FPC J5 / I2S J3+LS1；OV2640 DVP 已实测（见 §1）；MAX98357A I2S 40/41/42 测试音已实测出声（见 §5） |
| 设备拓扑 | Wokwi 单板网页仿真 | 两个设备 `real-dock-01` / `real-base-01` |

## 3. 上电前检查

1. 断电检查 5V/3V3/GND，确认无短路；所有模块共地。
2. 3V3 只给 OLED、ADS1115、DS18B20、HX711 逻辑、上拉；5V 给 HX711 VCC、超声、功放、蜂鸣器、TDS/浊度探头（按模块规格）。
3. 超声 Echo 必须 1k/2k 分压到 3.3V；HX711 应变片四线等长/屏蔽，模拟线远离无线充/DC-DC。
4. OV2640 FPC 方向/滑盖检测脚、音频 I2S 针号，先按 `docs/obsidian/附件/图纸_接线线束图.svg` 和产品原理图确认；未确认的保持 TBD。

## 4. 单项上电顺序

1. 只接 USB-C/5V，测 3V3；I2C 扫描：OLED `0x3C`、ADS1115 `0x48`。
2. 接 DS18B20：读室温；手捏应上升。失败查 4.7k 上拉/GPIO6。
3. 接 HX711：去皮，放 100g/500g 砝码；记录 `set_scale` 与回零。HX711 不 ready 时不要阻塞式 `tare()`。摄像头板用 GPIO1/2 + 固件 `/weight`（`?tare=1`/`?scale=`），2026-12-12 读取、去皮与 200 g 单点标定已实测（`scale=401.39`，读数 199.9–200.0 g；卸载后零漂约 -3 g，空载重新去皮回零）。
4. 接超声：不同距离读数稳定；确认 Echo 分压。
5. 接 TDS/浊度到 ADS1115 AIN1/AIN2：先用已知电压/标准液记录 raw/mV；再按 `docs/obsidian/面包板验证方案.md` 标定。TDS 温度补偿使用 DS18B20。
6. 接按键/LED/蜂鸣器：确认极性、限流、NPN 驱动。
7. 相机/音频：只按接线图验证供电/连接；当前固件未完成产品级取流/语音，不把 part demo 当业务闭环。

## 5. 编译/烧录

### Dock S3

```bash
# Arduino/PlatformIO 使用 tools/hardware_lab/firmware/desk-dock-s3/sketch.ino
# 真板编译必须：
#   USE_EMU_INPUTS=0
#   USE_ADS1115 按实际水质前端（dock 默认 0；水质在瓶底）
#   USE_WIFI_MQTT=0 走串口桥，或 1 走直连 MQTT
```

### Base S3

- 新增 `tools/hardware_lab/firmware/bottle-base-s3/sketch.ino`：
  - `MODEL "desk-dock-s3"`（后端兼容）、`DEVICE_ID "real-base-01"`、`CHIP "esp32s3"`
  - I2C SDA4/SCL5、ADS1115 0x48、DS18B20 GPIO6
  - `USE_ADS1115=1`、`USE_EMU_INPUTS=0`
  - 串口 SBJSON 或 `USE_WIFI_MQTT=1`
- 编译前确认 ADS1115/OneWire/DallasTemperature 库；真实 TDS/浊度公式与固件一致。

### 数据上线

```bash
# 串口桥（推荐先跑通）
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id real-dock-01 --model desk-dock-s3 \
  --source serial:/dev/cu.usbmodem... --hold

./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id real-base-01 --model desk-dock-s3 \
  --source serial:/dev/cu.usbmodem... --hold
```

- 直连 MQTT 时确认固件已订阅 `command`/`reminder/command`/`ota/command`，否则 App 命令/提醒/OTA 会等待。
- App 绑定 `real-dock-01`/`real-base-01`；后台核对 heartbeat 水质/重量/在线状态。

### 喝一杯水（`smart-bottle-s3`，2026-12-11 新增）

分工：**板子只出图**（OV2640 → HTTP MJPEG），**推理在 Mac**（`tools/posture_lab` 的 MediaPipe），结果经 `sb-sim bridge --format posture-events` 进后端和 App。端侧 S3 推理本轮没做。

烧录分三步，顺序不能换：

1. **手动进下载模式**（MicroPython 的 4001 端口 esptool 连不上，`--before usb-reset` / 1200bps touch / REPL 里拉低 GPIO0 再 `machine.reset()` 都实测失败）：按住 BOOT（GPIO0）→ 点一下 RST → 松开 BOOT，然后 `ls /dev/cu.usbmodem*` 找重新枚举的端口。
2. **16 MB 备份**（覆盖烧录的唯一退路；文件必须正好 16777216 字节，存家目录、不进仓库）：

   ```bash
   ESPTOOL=~/.platformio/packages/tool-esptool/esptool   # v5.4.0，子命令是连字符形式
   $ESPTOOL --chip esp32s3 -p <端口> -b 460800 --before no-reset flash-id   # 必须报 16MB
   $ESPTOOL --chip esp32s3 -p <端口> -b 460800 \
     --before no-reset --after no-reset \
     read-flash 0 0x1000000 ~/smart-bottle-s3-backup-$(date +%Y%m%d).bin
   ```
3. **一次调用写四个镜像**（`--after no-reset` 让芯片留在下载模式，紧接烧录不用再按 BOOT；拆成四条会中途复位连不上）：

   ```bash
   B=tools/hardware_lab/firmware/smart-bottle-s3/.pio/build/smart-bottle-s3
   BOOT_APP0=~/.platformio/packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin
   $ESPTOOL --chip esp32s3 -p <端口> -b 460800 \
     --before no-reset --after watchdog-reset \
     write-flash -z --flash-mode dio --flash-freq 80m --flash-size 16MB \
     0x0 $B/bootloader.bin  0x8000 $B/partitions.bin \
     0xe000 $BOOT_APP0      0x10000 $B/firmware.bin
   ```

   > USB-Serial-JTAG 上 esptool v5.4.0 的 `--after hard-reset` 只打印 `Hard resetting via RTS pin...`，芯片实际仍停在下载模式（下次连接报 `Stub flasher is already running`，app 不运行）。改用 `--after watchdog-reset` 实测能真正重启进 app；`--after usb-reset` 不是合法值（只有 `--before usb-reset`）。

构建：`uvx --from platformio pio run -d tools/hardware_lab/firmware/smart-bottle-s3 -e smart-bottle-s3`（本机 `pio` 不在 PATH；工程里不能加 `espressif/esp32-camera` 到 `lib_deps`，framework 已带预编译库）。

`platformio.ini` 里两个容易踩的键：

- `board_upload.flash_size = 16MB`（`board_build.flash_size` 从不被读）。
- `board_build.memory_type = qio_opi` + `-DBOARD_HAS_PSRAM`。N16R8 的 8 MB PSRAM 是八线（OPI），板 json 默认拼出 `qio_qspi` 会丢 PSRAM。**判 PSRAM 用 `esp_psram_get_size()`，不要用 `psramFound()`**：`qio_opi` 的 sdkconfig 有 `CONFIG_SPIRAM_BOOT_INIT`，此时 `psramInit()` 直接返回 true，`psramFound()` 恒真。

`secrets.h`（gitignored，不要提交/打印）：放到**工程根目录**（与 `sketch.ino` 同级），从 `desk-dock-s3/secrets.h.example` 复制，把 `WIFI_SSID`/`WIFI_PASSWORD` 换成 Mac 所在真实 **2.4 GHz** Wi-Fi，并**删掉 `WIFI_CHANNEL 6`**（那是 Wokwi-GUEST 的固定信道）；`secrets.h` 只作 WiFi 兜底，MQTT 凭据从烧录任务写入的 NVS `prov`（`mqtt_uri/mqtt_user/mqtt_pass`）读取。

两个实测坑：

- `platformio.ini` 必须有 `-I${PROJECT_DIR}`。`__has_include("secrets.h")` 从 `src/main.cpp` 出发只搜 `src/` 和 `-I` 路径，缺这个 flag 时根目录的 `secrets.h` 被**静默忽略**（clean build 后 `strings firmware.elf | grep 你的SSID` 为 0，加上后为 1）。
- macOS 已保存的 Wi-Fi 密码可直接取（不打印）：`security find-generic-password -s AirPort -a "<SSID>" -w > /tmp/.wp`，用完即删；可能弹钥匙串授权框。

**正常配网走 BLE，不依赖烧录时的 `secrets.h`**：App 绑定设备后搜索 `SB-S3-XXXX`，把 SSID/密码写入设备 NVS；固件启动时 NVS 优先，只有 NVS 为空才读 `secrets.h`。协议见 [`../device-management/provisioning.md`](../device-management/provisioning.md)。

**没有 NVS 凭证、没有 `secrets.h`，或 STA 连不上时，固件降级为 SoftAP**：SSID `s3cam-posture`、密码 `posture1234`、IP `192.168.4.1`，串口还会打印板子扫到的 2.4 GHz 列表（`# wifi scan: N networks` + SSID/信道/RSSI）——Mac 连这个热点就能取图，不需要知道家里 Wi-Fi 密码。此时 BLE 配网仍保持广播。

> 不能“跳过 Wi-Fi 直接起 HTTP”：`httpd_start()` 内部 `socket()`，lwIP 未初始化会断言崩溃（实测 `assert failed: xQueueSemaphoreTake queue.c:1709 (( pxQueue ))`，栈 `httpd_server_init` → `lwip_socket` → `sys_mutex_lock`）。`WiFi.mode(WIFI_STA/AP)` 才触发 `esp_netif_init()`；没凭证也必须先 `WiFi.mode()` 再 `httpd_start()`。这就是 2026-12-11 固件重启循环的真因。

串口日志（115200）通过的样子：

```
# cam boot
psram: found=1 size=8388608
# cam init rc=0 (ESP_OK) size=640x480
sensor: pid=0x26 ver=0x42 midh=0x7f midl=0xa2 addr=0x30
# wifi sta ip=192.168.2.174 rssi=-53
# http ready http://192.168.2.174/
JPEG: 640x480 len=7859 seq=1
```

真板实测（2026-12-11，板子 STA 连 `ChinaUnicom-FADA` ch1）：`192.168.2.174`，`curl /jpg` HTTP 200 / 7890 B / `JPEG 640x480`；`curl /stream` 6 s 得 65 个 JPEG 分片；OpenCV `VideoCapture(CAP_FFMPEG)` 5 s 读 69 帧（≈14 fps）。首帧可能偏黑（曝光未收敛），等 5 s 后正常。

HTTP 端点：`/`（提示）、`/jpg`（单帧 JPEG）、`/stream`（MJPEG，给 Mac 用）、`/status`（JSON，含 psram/frames/fps）、`/tone`（I2S 测试音）、`/play`（内置提示音）、`/playurl`（HTTP 流式播放 PCM WAV）、`/weight`（HX711 称重，80/81 双端口）。

**HX711 称重（2026-12-12 实测读取+标定）**：模块 7916042F（5 kg 秤架自带）接摄像头板空闲脚：DT→GPIO1、SCK→GPIO2、VCC→3V3、GND 共地；秤架红/黑→E+/E−、绿/白→A+/A−（以模块丝印为准）。`GET /weight` 返回 `{"ok","ready","raw","weight_g","scale","offset"}`；`?tare=1` 去皮、`?scale=<counts/g>` 标定、`?offset=<raw>` 恢复偏移（调试），三者写 NVS；**固件 1.0.5 起 App 设备页「空杯归零/砝码校准」通过 MQTT `tare_weight`/`calibrate_weight`（`known_g`）调用同一套逻辑并持久化**。HX711 约 10 Hz，接口 `wait_ready_timeout(300 ms)+read_average(3)`，同一秒连发三次均 `ready:true`；DOUT 常高（模块未接）时只返回 `ready:false`，不会卡死 HTTP。实测空载 raw≈417.8k、噪声约 ±40；`/stream` 占用时 `:81/weight` 仍可读；`/jpg`/`/play` 不受影响。**200 g 砝码标定：`scale=(498119-417841)/200=401.39 counts/g`，写入后连续 5 次读数 199.9–200.0 g**；`scale` 存 NVS，重启保留。**卸载后出现约 -3.0 g 零漂，空载重新 `?tare=1`（offset=416628）后读数 -0.1~+0.1 g**；换载后先重新去皮即可，无需重标 `scale`。100 g/500 g 线性仍待补测。**注意整片烧录（标准接入 `flash_device --mode full`）会擦掉 `hx711` NVS**：2026-12-15 重烧后 `bottle-0001` 读回 `scale=1/offset=0`，已恢复 `?scale=401.39&tare=1`（新 offset=414186，空载 0.2 g）；固件 1.0.2 起未标定（`scale=1`）时心跳省略 `weight_g`。

**称重→后台/App（2026-12-12 实测）**：当时固件还不连 MQTT，由 `sb-sim bridge` 加 `--weight-url http://<ip>:81` 每 1–2 s 拉 `/weight`，把克数写进 heartbeat（演示用 `--heartbeat-interval 3`）。2026-12-15 固件 1.0.1 已支持按 NVS `prov` 直连 MQTT 上报 `hello/status/heartbeat/LWT`（`client_id=device_id`，占用心跳会话；同一 device_id 不要再并行跑 bridge，否则互踢）；1.0.2 起真机自身心跳直接带 `weight_g` 和 `tds_ppm`（实测后端/心跳/`water_readings` 同步），**1.0.4 起固件自己按秤上直接喝/倒（±5 g 稳定 3 s，降/升 ≥15 g，1 g≈1 ml）发 `drink drank/refill` 并在变化时立即补发 heartbeat，不再需要 bridge 做喝水判定**；下列 bridge 命令仅用于独立 device_id 或 HTTP 端点实验室采集：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --source stdin --hold --presence --synthesize-hello \
  --weight-url http://192.168.2.174:81 --weight-interval 1 --heartbeat-interval 3 \
  --tds-url http://192.168.2.174:81 --tds-interval 5 \
  --calibration-error-g 0.1 --drink-detect \
  --audio-url http://192.168.2.174:81 --audio-clip-dir /tmp/sbclips
```

实测空载：后端 `devices.weight_g=0`、`device_heartbeats` 每 3 s 一条 0–1 g；App 进程内 `Device.weightG=0`，设备页「台面重量」读同一字段。**放 50 g 砝码后板子读 51.0–51.2 g，后端心跳与 App 均变 51（0→51 在 5 s 内）**；单点 200 g 标定在 50 g 处偏高约 1.1 g，低载段如需精确，用 50 g + 200 g 双点重算 `scale`。已有 posture-events bridge 时把上述参数加到它上面即可一条桥同时发坐姿+重量+TDS；**同 device_id 不要跑两条 bridge**（同 MQTT client_id 会互踢）。

**只保留真机 + 喝水联动（2026-12-12）**：本机后台已删除 `sim-dock-01` / `sim-base-01` / `e2e-app-01` / `e2e-run-01` / `wokwi-dock-01`，只保留 `s3cam-posture-01`（显示名「智能水杯真机」）；清空该设备的占位水质字段、32 条假 `water_readings` 和旧 retained app state。2026-12-12 当时 App 显示「水质未测」，不再显示 138 ppm；`--no-water` 让 heartbeat 的水质键保持 `null`，`measure_water` 回 `water_sensor_unavailable`。**2026-12-13 接上 TDS 后已去掉 `--no-water`，App 显示真实 TDS（实测 668 ppm）。**

**TDS/ADS1115 → bridge → App（2026-12-13 实测）**：当前单块摄像头板加 ADS1115，I2C **SDA=GPIO21 / SCL=GPIO38**（不是产品瓶底板的 GPIO4/5），ADDR→GND=**0x48**；TDS Board V1.0 的 `A/AOUT`→**AIN1**、`+`→5V、`-`→GND、`T1` 悬空。`smart-bottle-s3` 的 `GET /tds`（80/81 口都有）在清水中返回 `raw=2512/mv=314.00`（连续 5 次一致），同一杯水加盐后 `raw=19200/mv=2400.00`（2 次 2398–2400），前端响应正常；盐水超过模块 0–2.3V 标称上限，只做响应验证。启动串口打印 `# i2c device 0x48`。bridge 新增 `--tds-url http://<ip>:81`，按 DFRobot 曲线（25°C 参考，未标定）把 `mv` 换算为 `tds_ppm`，只发布 `tds_ppm`，不带模拟水温/浊度/电量。实测 `2400 mV → 668 ppm`，后端 `devices.tds_ppm=668`、`water_readings` 落 heartbeat/measure 两类记录，App 首页显示「水质 668 ppm / 偏高」。`--tds-url` 与 `--no-water` 互斥。**2026-12-15 固件 1.0.2 已把同样的 DFRobot 公式（25°C 参考）并入固件心跳 `tds_ppm`**，真机干探头悬空时 `mv` 会漂移（实测 362–1108 mV → 78–225 ppm），入水测量仍需标准液标定。

`--drink-detect` 用同一份 HX711 样本做状态机。默认模式：稳定载重 ≥10 g 持续 3 s → 记基线；重量掉到 10 g 以下 → `lifted`；放回后比基线少 ≥15 g → `drank`（1 g≈1 ml），多 ≥15 g → `refill`，差 ≤5 g → 不记（端起没喝）；持续离开 ≥20 min → `away` 并重置。**本机实际用法是不端起、直接在秤上喝/倒**，因此真机 bridge 固定加 `--drink-on-scale`：纯按稳定重量差记账，减少 ≥15 g → `drank`，增加 ≥15 g → `refill`，**不套用 10 g 端起阈值，重量可降到 10 g 以下或 0**。此模式下加减砝码也等同加水/喝水，符合当前产品规则。事件发到 `smartbottle/v1/devices/s3cam-posture-01/drink`，后端写 `drink_events`，App 首页“今天喝水”/喝水页读取。物理验证：空载去皮为 0 → 放水/砝码等 3 s 记基线 → 稳定减少 ≥15 g 等 3 s（日志 `drink drank N ml`）→ 后台新增 `drink_events`，App 今日次数/毫升数增加。状态机已有 47 个单测覆盖端起/放回、逐步卸砝码、秤上纯差值、补水、久离和阈值。

**2026-12-12 真机首测修正 + 复测通过 + 秤上模式定稿**：第一次实际端起时基线为 81.8 g，放回后 61.8 g，旧默认 `--drink-min-weight-g 80` 把放回重量误判为“仍在手上”，状态卡在 `lifted`，`drink_events` 未增加。默认阈值已降到 10 g，并新增 `81.8 g → 61.8 g` 回归测试。23:13 复测：先加水触发两次 `refill 20 ml`（61.8→81→101.7 g），再端起喝掉 20 g 放回，bridge 日志 `drink drank 20 ml`，后台 `drink_events` 新增 `drank`，App 首页显示 **1 次 / 20 ml / 完成 13%**。随后分次拿走秤上的标定砝码/重物，旧“秤上直接减少也记”逻辑产生 7 条假事件，曾改为默认只认端起/放回并清理。**23:28 用户确认实际用法是“不端起，直接在秤上喝/倒”，真机 bridge 改为固定 `--drink-on-scale` 纯差值模式：79.9→59.5 g 记 20 ml；59.5→8.8 g（50.7 g）因旧 on-scale 路径仍套 10 g 端起阈值被误判为 `lifted`，修复为纯差值后按实测补记 50 ml（`drink_events` id 5），App 为 3 次/90 ml。23:36 空载 8.5 g 执行 `?tare=1`（offset 416004）归零，容量按 500 ml，剩余=当前秤重，App 首页/设备页显示“剩余 / 容量”。** 以后秤上直接加减重量都会按水记账，不再要求端起；做砝码标定时如不想计入喝水，需先停 bridge 或临时去掉 `--drink-on-scale`。

**MAX98357A 喇叭测试（2026-12-12 实测出声）**：固件同时初始化 I2S0 TX，`GET /tone` 播放 1 kHz / 1 s。接线：BCLK→GPIO40、LRC→GPIO41、DIN→GPIO42、SD→3V3（悬空时芯片静音）、GAIN 悬空（9 dB）、Vin→5V、GND 共地；4Ω 3W 喇叭接模块蓝色端子 +/−（BTL 差分输出，任一端都不可接 GND/VCC）。`curl http://<ip>/tone` 返回 `{"tone":1000,"ms":1000,"ok":true}` 后以耳朵确认；`/jpg`、`/stream` 不受影响。

**提醒播放闭环（2026-12-12 实测）**：`sb-sim bridge --device-id s3cam-posture-01 --presence --hold --audio-url http://<ip>` 收到后端 `reminder/command` 后先播报，成功才回 `reminder action=spoken`，失败回 `skipped/audio_unavailable`。实测调度器 13:19 下发 posture 提醒 → 真板出声 → 数据库同一 `request_id` 行 `sent`→`spoken`，App `/reminders` 显示 `today_count=1 / 13:19 / 坐姿 / next 13:49`。

**TTS / 预置语音（2026-12-12 实测上岸）**：bridge 新增两种整句语音，最终都走真板 `GET /playurl?url=http://<Mac-IP>:<port>/c/<token>.wav&volume=`（固件拉 WAV → 重配 I2S 采样率 → 流式播放）：

```bash
# A. TTS：say 合成（Tingting）→ afconvert 16 kHz mono PCM → bridge 临时 HTTP 服务 → /playurl
./tools/hardware_lab/scripts/lab.sh bridge --device-id s3cam-posture-01 \
  --presence --hold --audio-url http://<ip> --tts
# B. 预置语音：先生成 <dir>/{drink,posture}.wav，再 --audio-clip-dir（优先于 --tts）
./tools/hardware_lab/scripts/make_voice_clips.sh /tmp/sbclips
./tools/hardware_lab/scripts/lab.sh bridge --device-id s3cam-posture-01 \
  --presence --hold --audio-url http://<ip> --audio-clip-dir /tmp/sbclips
```

实测日志：`tts posture voice=Tingting bytes=73020` → `audio server http://192.168.2.165:60735/` → `audio posture wav volume=60 -> {"ok":true}` → `reminder posture -> spoken`；换 `--audio-clip-dir` 后同样 `audio posture wav ... {"ok":true}`，数据库 id 67/68 均 `spoken`，播完 `/jpg` 仍 200。`say -v Flo/Eddy` 念中文只出 ~0.14 s，必须用 `Tingting`（或 `Meijia`）。bridge 自动探测朝板子方向的 Mac 内网 IP，可用 `--audio-serve-host` 覆盖；`--audio-timeout` 默认 15 s。App 上传录音/后端音频文件下发仍未做。

**摄像头→喇叭实时联动（2026-12-12 实测，用于演示视频）**：后端提醒是定时器（默认 30 min，demo 1 min），不跟单轮坐姿；要“驼背立刻响”用 bridge 本地钩子 `--slouch-remind`。固件同时把 `/tone`、`/play`、`/playurl` 注册到**音频专用 81 口**（第二个 httpd 实例），解决 80 口被 `/stream` 独占的问题。实测 `/stream` 占用时 `:81/play` 0.71 s、`:81/playurl` 2.2 s 播完 2.28 s 语音；合成 slouch 轮次触发 `audio posture wav -> {"ok":true}` + `slouch -> spoken score=42`。

```bash
# 终端 1：板子出图 + Mac 推理（窗口 "Posture Lab"，3 帧 / 1 s，约 5 s 一轮）
cd tools/posture_lab
.venv/bin/python posture_lab.py --stream-url "http://<ip>/stream" \
  --auto-calibrate-seconds 4 --auto-rounds 3 --round-frames 3 --round-interval 1 \
  --subject S01 --max-seconds 1800
# 终端 2：bridge 消费 events 文件，slouch 立即播报（音频走 81 口）
./tools/hardware_lab/scripts/lab.sh bridge --device-id s3cam-posture-01 \
  --format posture-events --source file:../posture_lab/data/events/<session>.jsonl \
  --follow --presence --synthesize-hello --hold \
  --audio-url http://<ip>:81 --audio-clip-dir /tmp/sbclips --slouch-remind --slouch-cooldown 10
```

录制节奏：坐直约 5 s（校准；窗口里按 `c` 可随时重做 5 s 校准）→ 明显塌肩或前倾并保持 2–3 s → 下一轮（约 5 s 内）判定 `slouch` → 喇叭念“坐直一点，别驼背”。声音用 App 设置音量（演示建议 100）。`--slouch-cooldown` 默认 15 s，演示可降到 10 s。窗口里可看到骨架与 `upright/slouch` 标签；App 同步收到 posture 记录。**注意：slouch 播报是 bridge 本地钩子，不会生成后端 `reminder_events`，App 的提醒计数/提醒列表不会增加**；后端提醒仍是定时器。

Mac 端一条龙：

```bash
curl -s -o /tmp/s3cam.jpg "http://<ip>/jpg" && file /tmp/s3cam.jpg   # 应报 JPEG image data, 640x480

cd tools/posture_lab
.venv/bin/python posture_lab.py \
  --stream-url "http://<ip>/stream" \
  --no-window --max-seconds 1800 \
  --auto-calibrate-seconds 5 --auto-rounds 20 \
  --subject S01 --distance 60 --lighting office
```

- `--stream-url` 先试 OpenCV+FFMPEG 打开 `/stream`（`isOpened()` 为假或第一帧读失败即判失败），然后退回轮询 `/jpg`（`JpegPollerSource`，5 秒内取不到第一帧就报错退出码 2），两条路共用同一个 `FrameSource` 接口。
- 前 5 秒坐直采基线；之后每 20 秒一轮 5 帧，事件写到 `data/events/<session>.jsonl`。
- 不需要键盘、不需要人标注 GT：`--auto-rounds` 在一轮抓满后立刻清 pending 并按间隔排下一轮，云端只吃 `round_captured`（带 `pred`/`score`）。

bridge（另一个终端，先起 posture_lab，否则 file 源找不到文件直接退出）：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 \
  --format posture-events \
  --source file:../posture_lab/data/events/<session>.jsonl --follow \
  --presence --synthesize-hello --hold
```

- `posture-events` 格式默认 `presence=False`，必须显式 `--presence` 才会发 hello/status/心跳并让设备在后台出现。
- **`--follow` 时 `--hold` 永远到不了**（file 源是 `while True` tail），心跳改由单独的 `_heartbeat_loop` 线程发。没有它，超过 90 秒没有新的 upright/slouch 就会被 `OnlineSweeper` 置离线，App「抽查」直接 409。停掉 posture_lab 3 分钟设备仍应在线的，就是这个线程在干活；此时「抽查」回 `result:"none"`（最近结果超过 60 s），属预期。
- `file:` 路径按 `tools/device_sim` 解析（`lab.sh bridge` 会 cd 进去）。
- **板子的 HTTP 服务是单客户端**：`posture_lab` 占着 `/stream` 时，另一个 `curl /jpg` 会超时（http=000），不代表板子/镜头挂了；要抓单帧先停 lab，或直接看 `data/frames/<session>.csv` 的 `brightness` 列。
- **`/stream` 可能静默卡死**（2026-12-11 实测）：帧时间戳会长时间不更新（如 19:18:21 → 19:27:01，约 9 分钟），随后日志 `camera read failed; stopping`，`posture_lab` 正常退出（exit 0）。判断流水线是否在跑要看 `pgrep -f posture_lab.py` 和最新 `data/events/*.jsonl`，不能只看 bridge 在线；恢复后重起一个新会话即可，不必重启板子。


## 6. 验收清单

- [ ] 断电无短路；5V/3V3/GND 正确；共地。
- [ ] I2C：OLED 0x3C、ADS1115 0x48。
- [ ] DS18B20 室温/手捏变化。
- [ ] HX711 去皮/100g/500g 线性、回零（`/weight` 读取、去皮、81 口并发与 200 g 单点标定 2026-12-12 已实测：`scale=401.39`，200 g 读数 199.9–200.0 g，卸载零漂约 -3 g、重新去皮后回零；100g/500g 多点线性待补）。
- [ ] 超声不同距离稳定。
- [ ] TDS/浊度 raw/mV 与标准液标定记录。
- [ ] 按键/LED/蜂鸣器。
- [ ] dock/base 分别上线；App 绑定；后台心跳/水质/重量。
- [ ] 相机 FPC 接线；MAX98357A I2S 接线与供电（产品级语音链路另验）。
- [x] MAX98357A 测试音：`curl /tone` 后 4Ω 3W 喇叭出声（2026-12-12 实测）。
- [x] 提醒播放闭环：调度器 `reminder/command` → bridge `--audio-url` → 真板 `/play` 出声 → `reminder spoken`，App 今日提醒计数 +1（2026-12-12 实测）。
- [x] TTS / 预置语音：bridge `--tts`（Tingting）或 `--audio-clip-dir` → 真板 `/playurl` 流式播放整句语音 → `reminder spoken`（2026-12-12 实测，id 67/68）。
- [ ] 摄像头链路（`s3cam-posture-01`）：串口 `psram: found=1 size=8388608` → `# cam init rc=0` → `sensor: pid=0x26` → `# wifi ip=` → `# http ready`；`curl /jpg` 得 640×480 JPEG；`/status` 有 `frames>0`。
- [ ] 坐姿识别：`posture_lab --stream-url` 窗口 HUD 出 fps、关键点压在肩上；`round_captured` 的 `pred` 随姿势变化（坐直 upright / 塌肩 slouch）。
- [ ] 上云：bridge 打出 `posture` 发布；`posture_records` 有新行；App「坐姿记录」刷新；「抽查」返回最近一轮。
- [ ] 不掉线：停掉 posture_lab 超过 3 分钟（>90 s 离线阈值），设备仍 `online`；「抽查」回「没抽到」而不是 409。
- [ ] 所有 TBD 项已在原理图/网表确认并回填 manifest。

## 7. 当前缺口

- 相机产品级链路：本轮已打通 **OV2640 → Wi-Fi MJPEG → Mac MediaPipe 坐姿 → bridge → App**，但**没做端侧 S3 推理**（framework 带 `esp-dl` 静态库，本机却没有任何 `.espdl` 姿态模型，精度/帧率未验证）。
- 摄像头独占 GPIO4–18，接了摄像头就不能同时接 dock 外设；`real-dock-01` 的完整外设组合需要换板或换引脚。
- 音频 I2S 引脚已定（GPIO40/41/42）；提醒播放闭环已通：内置提示音 `/play`，整句语音 `/playurl`（TTS 与预置 WAV 均实测）。App 上传录音 / 后端音频文件下发仍未做。
- BLE/无线充/电池管理未实现或不在此仓库；真实产品若需要，另立硬件/固件任务。
- C3 瓶底为 legacy；真实 S3 瓶底固件/ADS1115 标定需上板验证。
- 真实 OTA flash 写入/回滚未实现；OTA 状态机仍用 `sb-sim` 验证。
