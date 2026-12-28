---
name: flash-device
description: 按后台烧录任务给 smart-bottle 设备写入一机一密身份并烧录固件：创建任务 → 构建 → NVS → 整片/仅 app 烧录 → 读回校验 → 回传结果。
user-invocable: true
---

# 烧录设备（后台任务 → 本地脚本 → 硬件）

方案：`plans/005-device-provisioning-standard.md` §4.3 / §6.2。首批型号 **smart-bottle-s3**（喝一杯水，ESP32-S3-N16R8-CAM，16 MB）。

**认领码不随设备出厂**：任务与 NVS 里没有认领码。设备连上 Wi-Fi 并 `active` 后，用户在 App 申请，后台把 6 位码发到账号邮箱。

## 何时用

- 新板首次接入：后台预建身份 + 整片烧录。
- 研发改固件：只写 app（保留 bootloader/分区/WiFi NVS）。
- 产线批量：逐台创建任务、整片烧录、回传结果、导出标签。

## 前置

```bash
cd /Users/baymax/Code/smart-bottle
ls /dev/cu.usbmodem*                    # 串口存在；不唯一时显式 --port
curl -fsS <api-base>/healthz            # 后端可达
python3 tools/provision/flash_device.py --help
```

Windows（PowerShell）：`python tools\provision\flash_device.py --help`；串口默认自动枚举 `COM*`，不唯一时显式 `--port COM7`。manifest 的 `pio_env` 会直接调 PlatformIO，不需要 bash；`boot_app0` 会用 `PLATFORMIO_CORE_DIR`；NVS 生成器无 uv 时回退到当前 Python 的 `esp_idf_nvs_partition_gen`。

工位配置放 `~/.config/smart-bottle/station.toml`（600，勿提交），也可用参数/环境变量：

```toml
api_base = "http://127.0.0.1:8080"
station_key = "..."        # 首次配对自动写入；也可填旧版 STATION_API_KEYS 之一
admin_email = "admin@example.com"   # 管理员登录邮箱；验证码用 --admin-code 传入
port = "/dev/cu.usbmodem1101"
station_id = "lab-01"
```

环境变量：`SB_API_BASE`、`SB_STATION_KEY`、`SB_ADMIN_EMAIL`、`SB_ADMIN_CODE`、`SB_PORT`、`SB_STATION_ID`。
管理员登录走邮箱验证码：先 `create_task.py --send-code --admin-email <邮箱>` 或管理端登录页点「获取验证码」，再用 `--admin-code` 传入 6 位码（单次有效，脚本进程内只登录一次）。

**工位配对（推荐）**：`station_key` 留空即可。首次运行 `flash_device.py` / `create_task.py` / `dev_flash.py` / `flash_station.py` 时，命令行显示配对码并发起请求；管理员在管理端「设备接入 → 工位」点「同意」后，凭证自动写入 `station.toml`（600），之后直接运行。每台工位独立令牌，可在管理端吊销。显式 `--station-key` / `SB_STATION_KEY` / 配置里的 key（含旧版共享 `STATION_API_KEYS`）优先于自动配对。

## 流程 A：单台正式烧录

1. 后台建任务并导出本地任务文件（含设备凭证，0600）：

```bash
python3 tools/provision/create_task.py \
  --device-id cam-0001 --model smart-bottle-s3 \
  --wifi-ssid <lab-ssid> --wifi-pass <lab-pass> \
  --admin-email "$SB_ADMIN_EMAIL" --admin-code "$SB_ADMIN_CODE" \
  --station-key "$SB_STATION_KEY"
```

输出 `~/.config/smart-bottle/tasks/<task_id>.json`。`--no-task-file` 只建任务；之后在另一台机器用 `--task-id` + `X-Station-Key` 拉取。

2. 烧录（默认整片；首次/换布局必须整片）：

```bash
python3 tools/provision/flash_device.py \
  --task-file ~/.config/smart-bottle/tasks/<task_id>.json \
  --port /dev/cu.usbmodem1101 \
  --backup ~/backups/cam-0001-16MB.bin
```

整片写 `0x0 bootloader + 0x8000 分区表 + 0x9000 NVS + 0xe000 boot_app0 + 0x10000 app`，一次 `write-flash` 完成，再 `verify-flash` 读回比对。完成后脚本自动回传 success（app SHA-256）。

3. 设备上电：Wi-Fi 连上后固件自动 `POST /api/v1/device/activate`，后台 `pending → active`。串口日志应出现：

```text
# prov identity device_id=cam-0001 api_base=http://... token=set
# wifi sta ip=...
# activated device_id=cam-0001 status=200
```

4. App：登录同一账号 → 设备页输入 device_id / 扫码 → 申请认领码 → 查收邮箱 → 输入 6 位码绑定。后台管理端不再展示认领码。

真机联调（手机 + ESP32 走局域网）：本地 lab compose 默认网关只绑 `127.0.0.1`。叠加
`deploy/compose.lan.yaml` 并把 `.env` 的 `PUBLIC_BASE_URL` / `MQTT_WS_PUBLIC_URL` 改为开发机
LAN IP 后重建 backend/gateway；随后**新建任务并重烧**，因为 `api_base` 是拉取任务时写入 NVS 的。
Android 真机用 `flutter build apk --debug --dart-define=API_HOST=<LAN_IP> --dart-define=API_PORT=8080`
构建后 `adb install -r`；需打开蓝牙并授予「附近设备」权限。实测通过：扫描 `SB-S3-EE68` →
写 WiFi → 设备重启 → NVS 回读含 `wifi/ssid/pass` → 邮箱认领码绑定。

## 流程 B：研发只写 app

```bash
python3 tools/provision/dev_flash.py --device-id dev-mac-01 \
  --wifi-ssid <lab-ssid> --wifi-pass <lab-pass> \
  --port /dev/cu.usbmodem1101 \
  --admin-email "$SB_ADMIN_EMAIL" --admin-code "$SB_ADMIN_CODE" \
  --station-key "$SB_STATION_KEY"
```

- 默认 app + NVS 同一次烧录，保留 bootloader/分区表；`--full` 才整片。
- 复用已有任务：`--task-file <path>`，不再调后台。
- 不想回传：`--no-report`（后台不会记录本次烧录）。

## 流程 C：产线批量

```bash
python3 tools/provision/flash_station.py \
  --batch sn-list.csv --station-id station-01 \
  --labels ~/labels/$(date +%F)-labels.csv \
  --admin-email "$SB_ADMIN_EMAIL" --admin-code "$SB_ADMIN_CODE" \
  --station-key "$SB_STATION_KEY"
```

`sn-list.csv` 支持表头或纯行：

```csv
device_id,model,wifi_ssid,wifi_pass,firmware_version
cam-0101,smart-bottle-s3,line-wifi,line-pass,1.0.0
cam-0102,smart-bottle-s3,,,
```

- 逐台串行，每台一个后台任务；单台失败默认停止，`--keep-going` 继续。
- 标签 CSV 只含 `device_id/task_id/status/firmware_sha256/station_id/time/error`，**不含认领码/密钥**。
- 小批先用 `--max 3`；`--dry-run` 只解析清单，不建任务、不碰串口。

## 硬边界

- **不打印** MQTT 密码、activation token、Wi-Fi 密码、认领码；脚本已对日志/错误做脱敏。
- 任务文件、`station.toml`、`/tmp` 下的 NVS 镜像都含凭证：0600、用后删除、绝不提交。烧录结束脚本自动清理 NVS。
- `--task-id`/`--task-file` 的 `device_id` 与目标板不符时立即停止；不自动改身份。
- Secure Boot / Flash Encryption / eFuse 不在本技能默认路径，需单独评审后执行。
- 单工位串行，不同时烧两块；烧录/校验失败最多重试 2 次（默认 `--retries 2`），仍失败回传 failed 后停止。
- 后台不可达时用 admin 导出的任务文件降级；**不要手编 device_id/token**。
- 板子当前跑 Arduino 固件时 `--before usb-reset` 可自动进下载模式；已在下载模式用 `--before no-reset`。`--after watchdog-reset` 才会重启进 app。

## 排障

| 现象 | 处理 |
| --- | --- |
| `找不到串口` / 多个串口 | macOS/Linux：`ls /dev/cu.usbmodem*`；Windows：设备管理器看 `COMx`；显式 `--port`；重插 USB |
| `esptool 失败` / 连不上 | 手动 BOOT+RST 进下载模式，`--before no-reset`；换数据线/USB 口 |
| `verify-flash` 不一致 | 不重试身份；重跑整片烧录，再失败检查 flash 型号（`flash-id` 应 16MB） |
| `uvx` 拉 platformio 超时 | 设 `PIO_BIN` 指向已装 `pio`（Windows 的 `pio.exe` 同样可用）；或安装 platformio |
| NVS 生成失败 | 有 uv 时首次会联网装 `esp-idf-nvs-partition-gen`；没有 uv 时 `pip install esp-idf-nvs-partition-gen`，离线机设 `NVS_PARTITION_GEN` 指向本地命令 |
| 激活一直失败 | 串口看 `api_base` 是否可达、Wi-Fi 是否 2.4 GHz；用 `curl -X POST <api_base>/api/v1/device/activate` 手测 |
| 绑定提示 404 | 设备尚未 active、认领码过期/尝试超限；App 重新申请 |

## 关键文件

- `tools/provision/manifests/smart-bottle-s3.json`：16 MB 布局、偏移、构建命令、NVS size `0x5000`。
- `tools/provision/common.py`：任务拉取/回传、NVS 生成、esptool 封装、读回校验。
- `tools/provision/flash_device.py` / `dev_flash.py` / `flash_station.py` / `create_task.py`。
- 固件 `tools/hardware_lab/firmware/smart-bottle-s3/sketch.ino`（`prov` NVS + activation task）。
- 后端：`server/app/api/admin/provisioning.py`、`server/app/api/station.py`、`server/app/api/device/activate.py`。
