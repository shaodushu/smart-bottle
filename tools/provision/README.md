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

## 依赖

- Python 3.11+（`tomllib`）。
- esptool：优先 `~/.platformio/packages/tool-esptool/esptool`，否则 `esptool`/`uvx`。
- NVS 生成：`uv run --with esp-idf-nvs-partition-gen`（首次联网下载）；离线环境用
  `NVS_PARTITION_GEN` 指向已安装命令。
- 构建：`bash build.sh`（内部用 `pio` / `uvx --from platformio` / `PIO_BIN`）。

## NVS 键

`wifi/ssid`、`wifi/pass`、`prov/device_id`、`prov/mqtt_uri`、`prov/mqtt_user`、
`prov/mqtt_pass`、`prov/api_base`、`prov/activation`。NVS key 上限 15 字符，所以
activation token 的键是 `activation`。镜像固定 `0x9000/0x5000`（16 MB 布局）。

## 安全

- 任务文件、`station.toml`、临时 NVS 镜像都含设备凭证；0600、用后删除、勿提交。
- 日志统一脱敏；不打印 MQTT 密码 / activation token / WiFi 密码 / 认领码。
- 认领码由用户在 App 申请、后台邮件下发，不进入任务、批次包或标签。
