---
name: start-hardware
description: 启动 smart-bottle 真机硬件链路：检查 ESP32-S3-CAM、起 sb-sim bridge（HX711 称重/TDS/音频/喝水），可选 posture_lab 坐姿。
user-invocable: true
---

# 启动真机硬件（smart-bottle）

2026-12-15 实测：单块 **ESP32-S3-N16R8-CAM**，IP `192.168.2.174`，当前已通过激活/配网绑定为 `bottle-0001`（硬件 model `smart-bottle-s3`，固件 **1.0.5** 直连 MQTT）。板载 OV2640；HX711 接 GPIO1/2；ADS1115 + TDS Board V1.0 走 GPIO21/38、0x48；MAX98357A 走 GPIO40/41/42。旧固件 `s3cam-posture-01` + `sb-sim bridge` 仅适用于 1.0.2 之前固件；**1.0.3+ 不需要 bridge**，固件自己发 hello/status/heartbeat（含 weight_g/tds_ppm），并订阅 `command`/`reminder/command`/`settings`/`ota/command`。**1.0.4 起固件自己按称重做喝水判定**（`--drink-on-scale` 规则：稳定 ±5 g/3 s，降 ≥15 g 发 `drink drank`、升 ≥15 g 发 `drink refill`，发 drink 前先补发 heartbeat 让 App 台面重量/今日喝水即时更新；tare/calibrate 后重建基线）。**1.0.5 起 MQTT `command` 支持 `tare_weight` / `calibrate_weight`（带 `known_g`），App 设备页「空杯归零 / 砝码校准」已走 `/api/v1/app/weight/tare` / `/weight/calibrate` → 后端 → 固件，写 NVS `hx711` 并回结果；`/weight?offset=<raw>` 可直接恢复 offset。**

最简顺序：`lab.sh up` → 本技能 §1.0 确认固件直连 + 起 `posture_service.py` → `start-app` 技能起 App。

## 1.0 固件 1.0.3 直连（当前路径）

```bash
cd /Users/baymax/Code/smart-bottle
# 坐姿抽查依赖：固件会 POST 到 http://<api_base 主机>:8090/infer
tools/posture_lab/.venv/bin/python tools/posture_lab/posture_service.py --port 8090 &
curl -s http://127.0.0.1:8090/healthz          # {"ok":true,...}
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.2.174/jpg
# 串口应看到: # mqtt connected device_id=bottle-0001 subs=command,reminder/settings/ota
# DB 验证: devices.id='bottle-0001' online=1 fw_version=1.0.3 weight_g/tds_ppm 随心跳更新
```

- 抽查链路：App/后端发 `posture_check` → 固件抓帧 POST `:8090/infer` → 回 `command/result` → 若 slouch/upright 上传快照 `/api/v1/app/posture/snapshot`（record_id=request_id）→ 后端写 `posture_records` → 若是 slouch 后端发 `reminder/command`（预置 WAV URL）→ 固件播 WAV 并回 `reminder` ack（`reminder_events.action=spoken`）。
- `measure_water` 命令固件直接读 TDS 回 `{"ppm":N}`。
- 固件 NVS `prov/posture_url` 可覆盖推理地址（默认由 `prov/api_base` 主机名拼 `:8090/infer`）。
- `ota/command` 目前只打日志，未实现 OTA。
- 已知未修：本机 Docker 后端容器无法访问板子 LAN `192.168.2.174:80`，`/api/v1/app/posture/live` 返回 503；`claim-auto` 对已有绑定的新设备会返回 403（检查顺序问题）。

## 0. 前置检查

```bash
cd /Users/baymax/Code/smart-bottle
curl -s http://192.168.2.174:81/weight   # {"ready":true,...,"weight_g":...}
curl -s http://192.168.2.174:81/tds      # {"ready":true,...,"mv":...}
curl -s -o /tmp/s3cam.jpg http://192.168.2.174/jpg && file /tmp/s3cam.jpg  # 640x480 JPEG
curl -fsS http://127.0.0.1:8080/healthz  # {"status":"ok",...}
```

- 板子不在 `192.168.2.174`：看路由器或串口日志 `# wifi sta ip=...`；换 IP 后下面命令里的 `192.168.2.174` 全部替换。
- 后端没起：`./tools/hardware_lab/scripts/lab.sh up`。
- 同一 `device_id` 只能有一条 bridge；先 `pgrep -fl 'sb-sim bridge'`，有旧进程先停。

## 0.5 烧录固件（改了 `sketch.ino` 后）

当前真机代码：`tools/hardware_lab/firmware/smart-bottle-s3/sketch.ino`（唯一源码；`src/main.cpp` 由构建脚本复制生成，gitignored）。**烧录不会自动发生**，改完代码要手动编译 + 烧录。

### 编译

```bash
cd /Users/baymax/Code/smart-bottle/tools/hardware_lab/firmware/smart-bottle-s3
mkdir -p src && cp sketch.ino src/main.cpp
cd /Users/baymax/Code/smart-bottle
uvx --from platformio pio run -d tools/hardware_lab/firmware/smart-bottle-s3 -e smart-bottle-s3
```

产物：`tools/hardware_lab/firmware/smart-bottle-s3/.pio/build/smart-bottle-s3/firmware.bin`。

### 烧 app（日常改代码，只写 0x10000）

板子当前跑着 Arduino 固件时，USB-Serial-JTAG 可用 `--before usb-reset` 自动进下载模式：

```bash
cd /Users/baymax/Code/smart-bottle
PORT=$(ls /dev/cu.usbmodem* | head -1)   # 多口时手动选；如 /dev/cu.usbmodem1101
uvx --from esptool esptool --chip esp32s3 -p "$PORT" -b 460800 \
  --before usb-reset --after watchdog-reset \
  write-flash -z --flash-mode dio --flash-freq 80m --flash-size 16MB \
  0x10000 tools/hardware_lab/firmware/smart-bottle-s3/.pio/build/smart-bottle-s3/firmware.bin
```

### 首次/换 bootloader/分区表（四个镜像一次写）

```bash
B=tools/hardware_lab/firmware/smart-bottle-s3/.pio/build/smart-bottle-s3
BOOT_APP0=~/.platformio/packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin
uvx --from esptool esptool --chip esp32s3 -p "$PORT" -b 460800 \
  --before usb-reset --after watchdog-reset \
  write-flash -z --flash-mode dio --flash-freq 80m --flash-size 16MB \
  0x0 $B/bootloader.bin 0x8000 $B/partitions.bin 0xe000 $BOOT_APP0 0x10000 $B/firmware.bin
```

- **四个镜像必须在同一次 `write-flash` 里写完**；拆开调用会复位到还没生效的 app。
- 板子已经在下载模式（刚备份过/手动 BOOT+RST）时，把 `--before usb-reset` 换成 `--before no-reset`，端口可能重新枚举，重新 `ls /dev/cu.usbmodem*`。
- `--after watchdog-reset` 才会真正重启进 app；`--after hard-reset` 可能停在下载模式。
- **首次烧录前先备份 16 MB**（`flash-id` 必须报 16MB，`read-flash 0 0x1000000` 文件正好 16777216 字节）；完整命令和 MicroPython 手动进下载模式见 `tools/hardware_lab/firmware/smart-bottle-s3/README.md` §烧录。
- `secrets.h` 放工程根目录（gitignored，不要提交/打印）。改 Wi-Fi 后 PlatformIO 不会自动重编，需 `pio run -t clean` 或删 `.pio/build/smart-bottle-s3/src`。

烧完验证（IP 没变时）：

```bash
curl -s http://192.168.2.174:81/weight
curl -s http://192.168.2.174:81/tds
curl -s -o /tmp/s3cam.jpg http://192.168.2.174/jpg && file /tmp/s3cam.jpg
```

## 1. 旧固件/桥接模式（1.0.3 固件不需要；仅旧固件或需要 bridge 喝水检测时）

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --source stdin --hold --presence --synthesize-hello \
  --weight-url http://192.168.2.174:81 --weight-interval 1 \
  --tds-url http://192.168.2.174:81 --tds-interval 5 \
  --audio-url http://192.168.2.174:81 --audio-clip-dir /tmp/sbclips \
  --drink-detect --drink-on-scale \
  --calibration-error-g 0.1 --heartbeat-interval 3
```

- `--source stdin --hold`：bridge 保持在线；终端可不管，Ctrl-C 停。
- `--tds-url` 与 `--no-water` 互斥；接 TDS 时不要带 `--no-water`。
- `--drink-on-scale`：本机实际用法（不端起，直接在秤上喝/倒）；加减砝码也会被当成水。
- 语音片段先生成：`./tools/hardware_lab/scripts/make_voice_clips.sh /tmp/sbclips`。没有片段就加 `--tts`，或去掉 `--audio-clip-dir`。
- `--audio-url` 用板子的 81 口，避免和 `/stream` 抢 80 口。

验证：

```bash
./tools/hardware_lab/scripts/lab.sh status          # retained online:true
docker exec -i sb-backend python - <<'EOF'
import sqlite3
con = sqlite3.connect('/data/app.db')
print(list(con.execute("select online, weight_g, tds_ppm, last_heartbeat_at from devices where id='s3cam-posture-01'")))
print(list(con.execute("select weight_g, tds_ppm, received_at from device_heartbeats where device_id='s3cam-posture-01' order by id desc limit 3")))
EOF
curl -s 'http://192.168.2.174:81/weight?tare=1'     # 空杯去皮
curl -s http://192.168.2.174:81/tone                # 1 kHz 测试音
```

App 侧按 `start-app` 技能启动；设备页应显示在线、台面重量、TDS。

## 2. 旧坐姿链路（1.0.3 起已由 §1.0 的 `posture_service.py` + MQTT `posture_check` 取代）

坐姿需要 `posture_lab` 从板子 `/stream` 取图，并把事件 JSONL 喂给 bridge。**不能和上面的 stdin bridge 同时跑同一 device_id**；先停旧的。

```bash
# 终端 A：推理（无人值守；首次先坐直 5 秒做校准）
cd /Users/baymax/Code/smart-bottle/tools/posture_lab
.venv/bin/python posture_lab.py --stream-url http://192.168.2.174/stream \
  --no-window --max-seconds 1800 --auto-calibrate-seconds 5 --auto-rounds 20 \
  --subject S01 --distance 60 --lighting office

# 终端 B：找最新 events 文件（下面的 bridge 路径相对 tools/device_sim，要写 ../posture_lab/...）
cd /Users/baymax/Code/smart-bottle
ls -t tools/posture_lab/data/events/*.jsonl | head -1
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --format posture-events \
  --source file:../posture_lab/data/events/<session>.jsonl --follow \
  --presence --synthesize-hello --hold \
  --weight-url http://192.168.2.174:81 --weight-interval 1 \
  --tds-url http://192.168.2.174:81 --tds-interval 5 \
  --audio-url http://192.168.2.174:81 --audio-clip-dir /tmp/sbclips \
  --drink-detect --drink-on-scale --slouch-remind \
  --calibration-error-g 0.1 --heartbeat-interval 3
```

- `/stream` 约 8–9 分钟会静默断开；`posture_lab` 退出后重起新会话，新 events 文件，再起 bridge。
- `--slouch-remind` 是本地即时播报，不增加后端提醒计数。
- 只跑称重/TDS/音频时不需要 posture_lab。

## 3. 常见故障

- 板子端点都超时：先 `curl /jpg`；`/stream` 被 posture_lab 占用时 80 口会阻塞，81 口的 `/weight`、`/tds`、音频仍可用。
- `weight.ready:false`：HX711 没唤醒/线松；见 `hardware-lab` 技能的 HX711 掉电坑。
- App 重量不更新：bridge 的 `--weight-url` 没配，或 `ready:false` 时 bridge 保留上一次重量；直接 `curl /weight` 判断。
- 设备离线：bridge 忘记 `--presence`，或同一 device_id 被旧进程顶掉；`lab.sh status` 看 retained。
- TDS 离水约 2.4V 是正常饱和；入水后几百 mV。直连 AIN1，不加 10k 分压。

## 4. 停止

```bash
pkill -f 'sb-sim bridge --device-id s3cam-posture-01'   # 只停这条 bridge
./tools/hardware_lab/scripts/lab.sh down                # 停后端（保留数据卷）
```

## 关联

- 软件/App：`start-app` 技能。
- 相机/固件烧录、HX711/TDS/音频细节：`hardware-lab` 技能、`tools/hardware_lab/firmware/smart-bottle-s3/README.md`。
- 接线图：`docs/hardware-simulation/接入清单与接线图纸.html`。
