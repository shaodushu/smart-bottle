# tools/provision — 设备身份注入与烧录

按后台任务给 smart-bottle 设备写入一机一密 NVS 并烧录固件。标准流程与安全边界见
`plans/005-device-provisioning-standard.md` 和 `.claude/skills/flash-device/SKILL.md`。

## 命令

```bash
# 0. 管理员邮箱为邮箱验证码登录：先让后台发码到管理员邮箱（或直接在管理端登录页点「获取验证码」）
python3 tools/provision/create_task.py --send-code --admin-email "$SB_ADMIN_EMAIL"

# 1. 后台创建任务并导出 identity 到 ~/.config/smart-bottle/tasks/<id>.json (0600)
python3 tools/provision/create_task.py \
  --device-id cam-0001 --model smart-bottle-s3 \
  --wifi-ssid lab-wifi --wifi-pass lab-pass \
  --admin-email "$SB_ADMIN_EMAIL" --admin-code "$SB_ADMIN_CODE" \
  --station-key "$SB_STATION_KEY"

# 2. 整片烧录 + 读回校验 + 回传结果
python3 tools/provision/flash_device.py \
  --task-file ~/.config/smart-bottle/tasks/<id>.json \
  --port /dev/cu.usbmodem1101 --backup ~/backups/cam-0001-16MB.bin

# 研发：新建 dev 任务，只写 app + NVS
python3 tools/provision/dev_flash.py --device-id dev-mac-01 --port /dev/cu.usbmodem1101

# 产线：逐台整片烧录，输出不含密钥的标签 CSV
python3 tools/provision/flash_station.py --batch sn-list.csv --labels labels.csv
```

所有脚本支持 `--dry-run`（解析/打印，不建任务、不构建、不碰串口）。退出码：
`0` 成功、`2` 参数/配置、`3` 串口/烧录、`4` 校验、`5` 回传。

## 配置与配对

工位不需要手工配置密钥：首次运行 `flash_device.py` / `create_task.py` / `dev_flash.py` /
`flash_station.py` 时，如果本地没有工位凭证，脚本会在命令行显示配对码并在管理端
「设备接入 → 工位」生成一个待确认请求；管理员点「同意」后，脚本自动把
`api_base`、`station_key`、`station_id` 写入 `~/.config/smart-bottle/station.toml`（600），
之后直接运行即可。每台工位一把独立令牌，管理端可随时吊销。

`~/.config/smart-bottle/station.toml`（600）：

```toml
api_base = "http://127.0.0.1:8080"
station_key = "..."      # 首次配对成功后自动写入
admin_email = "admin@example.com"   # 管理员登录邮箱；验证码每次用 --admin-code 传入
port = "/dev/cu.usbmodem1101"
station_id = "lab-01"
```

旧版 `STATION_API_KEYS` 共享 Key 仍兼容（可写在 `station_key` / `SB_STATION_KEY` /
`--station-key`）；显式提供的 key 优先于自动配对。

环境变量：`SB_API_BASE`、`SB_STATION_KEY`、`SB_ADMIN_EMAIL`、`SB_ADMIN_CODE`、
`SB_PORT`、`SB_STATION_ID`、`ESPTOOL`、`NVS_PARTITION_GEN`、`PIO_BIN`。
管理员登录走邮箱验证码：先 `--send-code`（或管理端登录页获取），再用 `--admin-code` 传入 6 位码；
单个脚本进程只登录一次，`flash_station.py` 批量时复用同一会话。

## Windows（PowerShell）

2026-12-28 起支持 Windows 原生烧录，不需要 bash/uv：

```powershell
Set-Location E:\做个杯子\smart-bottle
$py = 'C:\Users\王鱼\AppData\Local\Programs\Python\Python312\python.exe'

# 1) 后台建任务并导出任务文件（管理员邮箱验证码；本地兼容共享 station key）
& $py tools\provision\create_task.py --device-id sb-xxxxxxxx --model camera-v1 `
  --wifi-ssid <ssid> --wifi-pass <pass> `
  --admin-email admin@local.dev --admin-code <6位码> `
  --station-key lab-station-key-001

# 2) 整片烧录到 COM7（--port 省略时自动找唯一的 COM 口）
& $py tools\provision\flash_device.py --task-file "$env:USERPROFILE\.config\smart-bottle\tasks\<task_id>.json" `
  --port COM7 --backup "$env:USERPROFILE\backups\camera-v1-16MB.bin"
```

- 工位配置：`%USERPROFILE%\.config\smart-bottle\station.toml`（首次配对/显式 `--station-key`）。
- 任务文件：`%USERPROFILE%\.config\smart-bottle\tasks\<task_id>.json`（0600，含凭证，勿提交）。
- 串口：Windows 自动枚举 `COM` 口；不唯一或找不到时显式 `--port COMx`。
- 构建：manifest 的 `pio_env` 存在时直接 `pio run -e <env>`，并自动同步 `sketch.ino -> src/main.cpp`；不再调用 `build.sh`。找不到 `pio` 时可用 `PIO_BIN` 指定。
- `boot_app0.bin`：manifest 里的 `~/.platformio/...` 会自动改为 `PLATFORMIO_CORE_DIR` 下的真实路径（本机为 `F:\platformio`）。
- 单测：`& $py -m unittest discover -s tools\provision\tests -v`（在仓库根目录执行；测试用 13 项）。

> CH340/CH343 串口板需要 `default-reset`：`bottle-v2` manifest 已默认此值；未显式指定时若 `usb-reset` 连接失败会自动回退。写入后的 `verify-flash` 沿用与写入相同的复位入口。

## 硬件版本（烧录前必须确认）

三款板子都是 ESP32-S3-N16R8，**只看芯片型号/Flash 容量无法区分**，按实物和任务里的型号走：

| 实物 | 任务/固件型号 | 固件说明 |
| --- | --- | --- |
| 带摄像头的一体板（旧款 OV2640 焊在板上） | `smart-bottle-s3` | 原 1.0.9，带板载摄像头 |
| 不带摄像头的新主控板 | `bottle-v2` | 首版 bring-up 1.0.0：复用主控固件、无摄像头继续启动；ADS1115/HX711/功放/WiFi/MQTT 沿用现有引脚；远程抓拍取帧等阶段 2 能力未实现 |
| 独立摄像头板 | `camera-v1` | 独立 OV3660/OV2640 摄像头，不经主控 FPC |

- 管理端「新建设备接入任务 → 设备型号」是明确的三选一，**不默认**任何版本；选错时 CLI 会因任务型号与 manifest 不一致而拒绝。
- `flash_device.py` / `dev_flash.py` 在单台烧录前会打印 `hardware_label` 并要求输入 `y` 确认；自动化/无人值守可加 `--yes`。
- `flash_station.py` 批量按批次清单的 `model` 列或 `--model` 选择，使用 `--yes` 语义，不逐台询问。

## 依赖（macOS / Windows）

- Python 3.11+（`tomllib`）。
- esptool：优先 `~/.platformio/packages/tool-esptool/esptool`，否则 `esptool` / `esptool.exe` / `python -m esptool`。
- NVS 生成：`uv run --with esp-idf-nvs-partition-gen`（首次联网下载）；离线环境用
  `NVS_PARTITION_GEN` 指向已安装命令；没有 uv 时自动回退到当前 Python 的
  `esp_idf_nvs_partition_gen` 模块（`pip install esp-idf-nvs-partition-gen`）。
- 构建：macOS/Linux 用 `bash build.sh`（内部用 `pio` / `uvx --from platformio` / `PIO_BIN`）；
  Windows 不需要 bash，由 manifest 的 `pio_env` 直接调用 PlatformIO。
- `boot_app0.bin`：manifest 的 `~/.platformio/...` 路径会自动解析到 `PLATFORMIO_CORE_DIR`
  （未设置时默认 `~/.platformio`）。

## NVS 键

`wifi/ssid`、`wifi/pass`、`prov/device_id`、`prov/mqtt_uri`、`prov/mqtt_user`、
`prov/mqtt_pass`、`prov/api_base`、`prov/activation`。NVS key 上限 15 字符，所以
activation token 的键是 `activation`。镜像固定 `0x9000/0x5000`（16 MB 布局）。

## 安全

- 任务文件、`station.toml`、临时 NVS 镜像都含设备凭证；0600、用后删除、勿提交。
- 日志统一脱敏；不打印 MQTT 密码 / activation token / WiFi 密码 / 认领码。
- 认领码由用户在 App 申请、后台邮件下发，不进入任务、批次包或标签。
