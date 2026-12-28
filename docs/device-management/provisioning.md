# 设备接入、WiFi 配网与认领

本文覆盖 `smart-bottle-s3`（喝一杯水）的完整接入链路：工厂写入一机一密 → 用户 BLE 配网 →
设备联网激活 → App 申请邮件认领码 → 绑定账号。方案背景见
`plans/005-device-provisioning-standard.md`。

## 标准流程

```text
工厂/后台                          用户 App                         设备
────────                           ────────                         ────
预建 Device + dynsec 客户端
生成 32-hex 设备密钥
整片烧录 NVS(prov) + 固件     →    上电，添加设备
                                    BLE 写入家庭 2.4G WiFi      →   保存 NVS、重启
                                                                    连 WiFi
                                                                    POST /api/v1/device/activate
后台 pending → active         ←                                    （device_id + token）
                                    点“发送认领码到邮箱”
后台生成 6 位一次性码
发到当前登录账号邮箱          →
                                    输入认领码                  →   绑定成功，claim code 作废
```

- **认领码不随设备出厂**，机身/包装/标签只有 `device_id`。设备联网并 `active`
  后，用户才能申请，后台把码发到账号邮箱。
- 若产线已在 NVS 写入 WiFi（工位/实验室），设备上电即可激活，用户可直接走
  “设备已联网，直接认领”。
- 认领码 TTL 10 分钟、一次性、绑定或过期即作废；重发受 60 秒冷却、每小时 5 次、
  最多 5 次尝试限制。

### 独立摄像头 `camera-v1`（分离式方案，阶段 1）

独立摄像头板也是 `Device`（独立 `device_id`、MQTT 一机一密、激活 token、IP、固件版本），
`hardware_model = "camera-v1"`，但**不绑定 App 账号**，直接对它绑定/认领返回 409。

1. 管理端「设备接入」创建任务时型号选 `camera-v1`；App 暂不接 `SB-CAM-*` 的 BLE 配网，
   因此任务要填写 `wifi_ssid` / `wifi_pass`，或烧录后再用其它方式写入 NVS `wifi`。
2. 工位用 `tools/provision/manifests/camera-v1.json` 整片烧录；固件工程
   `tools/hardware_lab/firmware/camera-v1/`（1.0.0，端点 `/jpg` `/stream` `/status`）。
3. 摄像头联网后 `POST /api/v1/device/activate`（`model=camera-v1`）并连 MQTT 上报
   `hello/status/heartbeat`（含 IP、MAC、固件版本）。
4. 管理端打开水杯主设备详情 →「摄像头」卡片 → 选择一个未被占用的 `camera-v1` 设备保存。
   一台摄像头只能关联一台主设备；解除关联只清 `camera_device_id`，不删摄像头设备。
5. App 只绑定水杯主设备；实时画面自动改用关联摄像头的 IP。详见
   [separate-camera.md](../design/separate-camera.md)。

注意：`camera-v1` 固件的相机引脚默认沿用旧板 ESP32-S3-EYE 映射，新摄像头板到货后必须按实物核对
（见固件 README）。本阶段真实 OTA、按 MAC 自动选固件/自动关联尚未实现。

## 设备身份与状态

- `device_id`：3–64 位小写字母、数字、`_`、`-`；MQTT username = `device_id`。
- 每设备 32-hex 随机密码，由后台创建时生成，同时写入 dynsec 和设备 NVS。
- 状态机：`pending`（预建）→ `active`（设备联网）→ `bound`（用户认领）→
  `disabled/retired`（吊销/报废）。
- 新流程设备 `claim_required=true`；旧设备仍用明示绑定码（`claim_required=false`），
  后台不会给旧设备发邮件认领码。
- MQTT allowlist：`DEVICE_AUTO_REGISTER=false` 时，未预建设备的消息直接丢弃。

## App 用户流程

1. 「添加设备」点「扫描附近设备」，点选蓝牙广播 `SB-S3-XXXX` 的水杯。App 连接后读取
   BLE info 特征（`6f2a0004-…`）的 JSON，自动取得整片烧录时写入 NVS 的 `device_id`
   （以及名称、固件版本、是否已联网），**用户不需要手填设备 ID**。
   若 info 里没有合法 `device_id`，App 会明确提示按「后台设备接入 / 整片烧录」重新烧录，
   不会静默或误绑定。`camera-v1`（广播名 `SB-CAM-XXXX`）会被水杯添加流程跳过；摄像头在
   管理端关联到主设备，不在这里添加。
2. 新设备：点「下一步：连接设备 WiFi」→ 自动选中刚识别的那台 BLE 设备 → 写入家里
   2.4G WiFi → 设备重启联网。已联网设备（1.0.9 起 NVS WiFi 连上后会关闭 BLE 广播）
   点「设备已联网？在局域网查找」：App 扫描当前 `/24` 网段的 `/status`，从返回的
   `model/device_id/fw_version` 识别在线水杯（接受 `smart-bottle-s3`、`bottle-v2`），
   选中后直接认领。局域网发现会列出在线设备，不要求 BLE 广播。
3. 认领页点「发送认领码到 `<账号邮箱>`」；后台校验设备 `active/在线` 且未绑定。
4. 邮件收到 6 位码后输入，绑定成功；认领码立即作废。
5. 绑定成功后设备归属该账号；解绑后设备回到 `active`，可被下一个账号重新认领。

> 管理端「新建设备接入任务」会自动预填一个新的设备 ID（`sb-` + 8 位十六进制），可改成
> 标签上的 ID 或重新生成。整片烧录会把该 ID 连同 WiFi/一机一密写入 NVS，这是 App 蓝牙
> 自动识别的前提。旧设备或未走接入流程的设备仍可用页面底部的「手动输入设备 ID /
> 旧设备绑定码」兜底。

旧设备仍在「添加设备」页展开「旧设备：用绑定码绑定」，输入管理端/包装提供的
`xxxx-xxxx-xxxx` 绑定码，绑定后再配网。

## 激活回调与 IoT MQTT 上报

`smart-bottle-s3` 固件在 WiFi 连上后仍保留激活回调（幂等兜底）：

```http
POST /api/v1/device/activate
Content-Type: application/json

{"device_id":"cam-0001","activation_token":"<NVS prov/activation>","fw_version":"1.0.2","model":"smart-bottle-s3"}
```

- 后台只存 token 的 HMAC-SHA256，不存明文；校验通过后 `pending → active`。
- 幂等：设备每次重启都可调用；`disabled/retired` 返回 403。
- 激活失败重试 3 次（间隔 3 s），串口日志只打印 `device_id` 与状态，不打印 token。
- 首条 MQTT `hello/status/heartbeat` 同样可触发 `active`。

固件同时作为 IoT 设备直连 MQTT（esp-mqtt；固件 1.0.1 起，1.0.2 起心跳并入重量/TDS）：

- 连接参数来自 NVS `prov`：`mqtt_uri`（当前为 `ws://<LAN_IP>:8080/mqtt`）、
  `mqtt_user`、`mqtt_pass`，MQTT `client_id = device_id`（dynsec ACL
  按 `%c` 限到 `smartbottle/v1/devices/<device_id>/#`）。
- 连接成功发布 `hello`、retained `status(online=true)`，之后每 30 s 发一条
  `heartbeat`（model/fw_version/rssi/ip/ssid/uptime_s/free_heap_bytes；1.0.2 起
  可选 `weight_g`（HX711 已标定且有样本）与 `tds_ppm`（ADS1115 读取成功，按
  DFRobot 曲线 25°C 参考换算），传感器缺失/未标定/读失败时省略对应字段）；后端收到
  任一消息即置 `online=true`，90 s 无心跳由后台判离线。
- 连接时注册 retained LWT：断线后 broker 发布
  `status {"online":false,"reason":"lwt"}`，后端随即置离线。
- `loop()` 在 `streamActive` 早退之前调用 `mqttTick()`，MJPEG 推流期间心跳不中断。
- 串口日志只打印 `device_id`/`mqtt_uri` 与 `mqtt_pass=set|missing`，不打印密码。

## BLE GATT 约定

| 用途 | UUID | 属性 |
| --- | --- | --- |
| 配网服务 | `6f2a0001-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | — |
| 数据写入 | `6f2a0002-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | Write / Write Without Response |
| 状态 | `6f2a0003-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | Read / Notify |
| 设备信息 | `6f2a0004-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | Read（JSON） |

广播名 `SB-S3-XXXX`，后四位取自 eFuse MAC；广播包含配网服务 UUID，App 用它过滤
扫描结果。设备信息 JSON 增加 `device_id` 与 `fw_version`（未烧录身份时无
`device_id`）。

### 数据格式

App 按行写入 ASCII/UTF-8，BLE 单包可能把一行拆开，板子按 `\n` 重新组行：

```text
SSID:HomeWiFi
PASS:password
```

- `SSID:` 行长 ≤ 32 字节；`PASS:` 行长 ≤ 63 字节，可为空（开放网络）。
- 板子收到 `PASS:` 行后立即保存并重启，不要求额外的 `APPLY`。
- 单行缓冲上限 256 字节，超长返回 `error:line too long`。
- `PING` → 状态 `pong`；`RESET` → 清空 NVS WiFi 后重启。

### 状态值

| 状态 | 含义 |
| --- | --- |
| `idle` | 空闲 |
| `connected` | App 已连上 |
| `ssid` | 已收到 SSID 行 |
| `saved` | 已写入 NVS，即将重启（App 以此判定成功） |
| `pong` | 收到 `PING` |
| `reset` | 已清空 NVS WiFi |
| `error:*` | 参数或指令错误，例如 `error:ssid empty` |

App 写包大小取 `MTU - 3`，限制在 20–180 字节；默认 MTU 下 20 字节，不需要先协商
MTU。

## NVS 布局

工厂烧录写入两个命名空间（`tools/provision` 生成镜像，offset `0x9000`，size
`0x5000`）：

| namespace | key | 说明 |
| --- | --- | --- |
| `wifi` | `ssid` / `pass` | 可选，工位/实验室 WiFi；用户 BLE 配网也会写这里 |
| `prov` | `device_id` | 设备 ID |
| `prov` | `mqtt_user` / `mqtt_pass` | 一机一密；固件 1.0.1 起用于直连 MQTT（`client_id = device_id`），1.0.2 起心跳带 `weight_g`/`tds_ppm` |
| `prov` | `mqtt_uri` | MQTT WebSocket 地址 |
| `prov` | `api_base` | 激活回调的 HTTP 根地址 |
| `prov` | `activation` | 激活 token（= 设备 MQTT 密码；NVS key 上限 15 字符） |

NVS key 最长 15 字符，故 token 键名是 `activation` 而不是 `activation_token`。

## 固件行为

实现见 `tools/hardware_lab/firmware/smart-bottle-s3/sketch.ino`：

- 启动读 NVS `wifi`、`prov`；`wifi` 为空才回落 `secrets.h`（原型兜底），再没有则
  SoftAP `s3cam-posture` / `posture1234` / `192.168.4.1`。
- WiFi 已连接且 `prov/device_id` 存在时，后台任务调用激活接口（不阻塞摄像头启动）。
- WiFi 已连接且 `prov` 有 `mqtt_uri/mqtt_pass` 时，esp-mqtt 以 `device_id`
  为 `client_id` 连接 broker，上报 `hello` / retained `status` / 30 s `heartbeat`
  与 retained LWT 离线状态（见「激活回调与 IoT MQTT 上报」）。
- STA 连接成功时仍保持 BLE 广播，便于已联网设备随时改 WiFi。
- 保存 WiFi 后 `ESP.restart()`。

串口关键日志：

```text
# prov identity device_id=cam-0001 api_base=http://... token=set
# wifi creds from nvs ssid=...
# wifi sta ip=...
# activated device_id=cam-0001 status=200
# ble provisioning ready name=SB-S3-XXXX
```

日志不打印 WiFi 密码或 activation token。

## 构建与烧录

统一走 `tools/provision`，不再手工拼 esptool。

### 硬件版本选择

三款硬件同为 ESP32-S3-N16R8，不能靠芯片探测区分，**必须按实物选择型号并烧对应 manifest**：

| 实物 | 型号 | 固件 |
| --- | --- | --- |
| 带摄像头一体板（旧款） | `smart-bottle-s3` | 1.0.9，板载 OV2640 |
| 不带摄像头的新主控板 | `bottle-v2` | 首版 bring-up 1.0.0，无摄像头继续启动；传感器/联网沿用，远程抓拍等阶段 2 能力未实现 |
| 独立摄像头板 | `camera-v1` | 独立摄像头固件 |

管理端创建任务时型号下拉必须人工选择；`flash_device.py` / `dev_flash.py` 烧录前会显示硬件名称并要求输入 `y` 确认（自动化可加 `--yes`）。`bottle-v2` 的 manifest 在 `tools/provision/manifests/bottle-v2.json`，固件在 `tools/hardware_lab/firmware/smart-bottle-s3/` 的 `env:bottle-v2` 下编译。

### 账号 WiFi 与 BLE 重新配网（固件 1.0.2+）

WiFi 属于账号/设备配置，不写死在代码或固件里：

- 服务端 `user_wifi_configs` 表按账号保存 WiFi：SSID 明文用于展示，密码用 `credential_secret` 派生的密钥做 **AES-GCM** 加密后存 `password_encrypted`；接口只对已登录且拥有该记录的账号返回解密值。
- App 接口：`GET /api/v1/app/wifi/saved` / `PUT /api/v1/app/wifi/saved`（`{"ssid","password"}`）。App 在 BLE 写入设备时同时把 WiFi 和当前后端的 `api_base`、`mqtt_uri` 一起下发，并由服务端加密保存 WiFi。
- 固件 `camera-v1` / `bottle-v2` 1.0.2 在联网状态下仍保持 BLE 可发现（`SB-CAM-*` 摄像头板也共用同一配网服务）；BLE 数据行新增可选 `API:<origin>` / `MQTT:<ws-uri>`，写入 `prov` NVS 后设备重启。这样 **电脑换 WiFi / IP 变化后，App 自动发现新后端，再用 BLE 把新 WiFi 和新后端地址一起写回设备**，不需要重烧。
- App 的“重新配网 / 添加设备”流程可以找到在线的主控板和独立摄像头：摄像头只更新 WiFi，不绑定账号；主控板仍按原流程自动认领/绑定。
- 注：`credential_secret` 更换后旧密文无法解密，需要重新保存 WiFi；生产环境请通过 HTTPS 访问 App API，并妥善保管该密钥。

管理端「设备接入」页也可以直接操作：

- 「新建设备接入任务」填写 `device_id`（必填）与型号，可选填写名称、固件版本、预写 WiFi；
  提交后后台生成一机一密、`ProvisioningTask` 与 dynsec 客户端。
- 任务列表显示「待烧录 / 工位已拉取 / 烧录成功 / 烧录失败」、设备接入状态、工位与
  固件 SHA-256；点「烧录命令」可复制 `flash_device.py --task-id ...`。
- 工位首次运行烧录命令时若本地没有凭证，会自动在命令行显示配对码并发起配对请求；
  管理端「设备接入 → 工位」点「同意」后，凭证自动写入 `~/.config/smart-bottle/station.toml`
  （0600，server 只存令牌 SHA-256），无需手工配置 `STATION_API_KEYS` 或复制 key。
  每个工位一把独立令牌，可在管理端随时吊销；旧的 `STATION_API_KEYS` 仍作为兼容方式保留。
- 批次包、批次列表与标签打印仍未实现（见 `plans/005` P2/P3）。

```bash
# 后台建任务 + 导出本地任务文件（命令行方式；管理端页面等价）
python3 tools/provision/create_task.py --device-id cam-0001 --model smart-bottle-s3

# 整片烧录 + 读回校验 + 回传结果
python3 tools/provision/flash_device.py --task-file ~/.config/smart-bottle/tasks/<id>.json \
  --port /dev/cu.usbmodem1101 --backup ~/backups/cam-0001-16MB.bin
```

研发只写 app：

```bash
python3 tools/provision/dev_flash.py --device-id dev-mac-01 --port /dev/cu.usbmodem1101
```

Windows（PowerShell，COM 口自动识别；不唯一时加 `--port COM7`）：

```powershell
$py = 'C:\Users\王鱼\AppData\Local\Programs\Python\Python312\python.exe'
& $py tools\provision\create_task.py --device-id sb-xxxxxxxx --model camera-v1 `
  --admin-email admin@local.dev --admin-code <6位码> --station-key lab-station-key-001
& $py tools\provision\flash_device.py --task-file "$env:USERPROFILE\.config\smart-bottle\tasks\<task_id>.json" `
  --port COM7 --backup "$env:USERPROFILE\backups\camera-v1-16MB.bin"
```

Windows 不需要 bash：`tools/provision` 会按 manifest 的 `pio_env` 直接调用 PlatformIO，
自动把 `sketch.ino` 同步到 `src/main.cpp`；`boot_app0.bin` 自动使用
`PLATFORMIO_CORE_DIR` 下的真实路径；NVS 生成器无 uv 时回退到当前 Python 模块。
串口默认枚举 `COM*`。详见 `tools/provision/README.md`。

产线批量、技能边界与排障见 `.claude/skills/flash-device/SKILL.md`。型号参数在
`tools/provision/manifests/{smart-bottle-s3,camera-v1}.json`：16 MB、`default_16MB.csv`、
NVS `0x9000/0x5000`、app `0x10000`。

固件单独编译：

```bash
cd tools/hardware_lab/firmware/smart-bottle-s3 && bash build.sh
```

Windows 可直接 `Copy-Item sketch.ino src\main.cpp -Force` 后 `pio run -e smart-bottle-s3`；
走 `tools/provision` 时这一步会自动完成。

## App 侧

- `lib/services/api/app_api_client.dart`：`requestClaimCode(deviceId)`。
- `lib/screens/onboarding/add_device_screen.dart`：新设备配网 / 已联网直接认领 /
  旧绑定码三个入口。
- `lib/screens/onboarding/wifi_setup_screen.dart`：`thenClaim=true` 时配网完成回
  认领页。
- `lib/screens/onboarding/claim_device_screen.dart`：申请邮件认领码、输入 6 位码绑定。
- `lib/services/ble/provisioning_protocol.dart`、`lib/services/ble/wifi_provisioner.dart`：
  BLE 扫描/写入。
- `flutter_blue_plus 2.3.17`（个人/非营利用途，连接时传 `License.nonprofit`）。

平台声明：

- iOS：`NSBluetoothAlwaysUsageDescription`；首次扫描由系统弹权限。
- Android：`BLUETOOTH_SCAN`（`neverForLocation`）、`BLUETOOTH_CONNECT`，Android 11
  及以下回落到 `BLUETOOTH` / `BLUETOOTH_ADMIN` / `ACCESS_FINE_LOCATION`。

## 验证状态

| 项 | 结果 |
| --- | --- |
| 后端 provisioning/激活/认领测试 | 58 项全通过（2026-12-14，含旧设备拒绝邮件认领） |
| 固件编译（含 prov + 激活回调） | 通过（2026-12-14，Flash 22.5%） |
| NVS 镜像生成 + 解析 | 通过：`wifi`/`prov` 两个 namespace、10 个 key 读回正确 |
| 工具 dry-run / 本地 API 端到端 | 通过：创建任务 → 拉取 identity → 写 0600 任务文件 |
| 云端部署冒烟（腾讯云 8080） | 通过（2026-12-14，`6c01a3d`）：4 容器 healthy、`/healthz` 200、station 无 Key 401 / 有效 Key 404、activate 422、admin provisioning 401、`provisioning_tasks` 表与新列就绪 |
| 生产测试数据清理 | 通过（2026-12-14）：5 台模拟设备及关联心跳/事件/OTA/固件/审计数据清零；共享 `device` dynsec 客户端已删除；后台设备/固件/部署列表均为 0 |
| 管理端「设备接入」页 | 已改为真机流程（产线烧录 → BLE 配网 → 激活 → 邮件认领码），移除模拟器命令与共享账号展示 |
| Android release APK | 已重建（2026-12-14，57.5 MB，含配网→认领流程） |
| `flutter analyze` | No issues found |
| `flutter test` | 64 项通过（含认领页发送/校验） |
| 真机整片烧录 | 通过（2026-12-15，`bottle-0001`，本地 lab 整片写入 + 读回校验 + 回传 success；修复 NVS 校验前误启动固件的问题） |
| 真机激活回调 | 通过（2026-12-15，`bottle-0001` 上电连 2.4G Wi-Fi 后自动 POST `/api/v1/device/activate` → `active`，`activated_at` 已写入） |
| 手机 BLE 扫描 → 写入 → 设备重启 | 通过（2026-12-15，Android 实机 24129PN74C/Android 17）：扫描到 `SB-S3-EE68`（-46 dBm）→ 写入 2.4G SSID/密码 → 设备重启；回读 NVS 确认 `wifi/ssid/pass` 已落盘且与写入值一致 |
| 手机邮件认领码绑定 | 通过（2026-12-15，同一 Android 实机）：App 申请认领码 → 邮件发送 → 输入 6 位码绑定成功，`devices.status=bound`、`user_devices` 已绑定、App 首页/我的显示设备、管理端设备详情显示归属账号 |
| 真机 IoT MQTT 上报 | 通过（2026-12-15，`bottle-0001` 刷固件 1.0.1）：以 `client_id=bottle-0001` 连 `ws://192.168.2.165:8080/mqtt`，`hello/status/heartbeat` → `devices.online=1`、`fw_version=1.0.1`、`ip=192.168.2.174`、`ssid=ChinaUnicom-FADA`、`rssi_dbm`、`uptime_s` 写入；心跳约每 30 s 落 `device_heartbeats`；事件出现「设备上线」；LWT 保留离线消息已配置（未单独强制断线验证） |
| 真机固件心跳重量/TDS | 通过（2026-12-15，`bottle-0001` 只刷 app 分区固件 1.0.2 保留 NVS）：心跳带 `weight_g=0`、`tds_ppm=106`（干探头漂移 78–225，换算与 bridge 公式一致）→ 后端 `devices.fw_version=1.0.2`、`weight_g=0`、`tds_ppm` 随心跳更新，`device_heartbeats` / `water_readings(source=heartbeat)` 落库。整片烧录会清 `hx711` 校准（曾上报未标定 414223 g），1.0.2 对未标定 `scale=1` 省略 `weight_g`；真机恢复 `?scale=401.39&tare=1`（offset=414186）后 `/weight` 读 0.2 g |

### 局域网真机联调（手机 + ESP32 直连开发机）

`deploy/compose.lab.yaml` 只把网关绑到 `127.0.0.1`（设备/手机无法访问）。需要真机联调时叠加
`deploy/compose.lan.yaml` 仅把网关暴露到局域网，broker 与管理端仍只绑本机：

```bash
# deploy/.env: PUBLIC_BASE_URL=http://<开发机LAN IP>:8080
#               MQTT_PUBLIC_HOST=<开发机LAN IP>
#               MQTT_WS_PUBLIC_URL=ws://<开发机LAN IP>:8080/mqtt
NGINX_IMAGE=docker.m.daocloud.io/library/nginx:alpine \
  docker compose -f deploy/compose.yaml -f deploy/compose.lab.yaml -f deploy/compose.lan.yaml \
  --env-file deploy/.env up -d backend gateway
curl -fsS http://<开发机LAN IP>:8080/healthz
```

- 改了 `PUBLIC_BASE_URL` 后需要新建烧录任务并重烧（`api_base` 在拉取任务时写入 NVS）；
  已有的 `station.toml` 中该服务器的工位令牌可继续使用。
- Android 真机 App 构建：`flutter build apk --debug --dart-define=API_HOST=<开发机LAN IP> --dart-define=API_PORT=8080`，
  再 `adb install -r`；真机需打开蓝牙并授予「附近设备」权限。
- 实机验证补充：设备 NVS 中 `prov/api_base` 必须是手机和 ESP32 都能访问的 LAN 地址，不能是 `127.0.0.1`。

## 已知边界

- 广播常开，BLE 层没有配对/加密：附近的人也能连上并写入 WiFi。Demo 阶段可接受；
  正式化建议加“按键进入配网 N 分钟”窗口、BLE passkey。
- 认领码是“知道 device_id + 登录账号”即可申请的弱证明；强证明可接订单/购买邮箱或
  BLE 近场令牌（方案 §10）。
- 设备只支持 2.4G；5G SSID 会连不上并回到配网模式。
- `RESET` 只清 NVS WiFi；如果固件仍带 `secrets.h`，重启后会回落到烧录 SSID。
- 目前公网入口是 HTTP 8080；启用 HTTPS/TLS 后再开 Secure Boot/Flash Encryption。
