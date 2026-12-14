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

## 设备身份与状态

- `device_id`：3–64 位小写字母、数字、`_`、`-`；MQTT username = `device_id`。
- 每设备 32-hex 随机密码，由后台创建时生成，同时写入 dynsec 和设备 NVS。
- 状态机：`pending`（预建）→ `active`（设备联网）→ `bound`（用户认领）→
  `disabled/retired`（吊销/报废）。
- 新流程设备 `claim_required=true`；旧设备仍用明示绑定码（`claim_required=false`），
  后台不会给旧设备发邮件认领码。
- MQTT allowlist：`DEVICE_AUTO_REGISTER=false` 时，未预建设备的消息直接丢弃。

## App 用户流程

1. 「添加设备」输入设备 ID（或扫描包装 SN）。
2. 新设备：点「下一步：连接设备 WiFi」→ BLE 写入家里 2.4G WiFi → 设备重启联网。
   设备已联网：直接点「设备已联网，直接认领」。
3. 认领页点「发送认领码到 `<账号邮箱>`」；后台校验设备 `active/在线` 且未绑定。
4. 邮件收到 6 位码后输入，绑定成功；认领码立即作废。
5. 绑定成功后设备归属该账号；解绑后设备回到 `active`，可被下一个账号重新认领。

旧设备仍在「添加设备」页展开「旧设备：用绑定码绑定」，输入管理端/包装提供的
`xxxx-xxxx-xxxx` 绑定码，绑定后再配网。

## 激活回调

`smart-bottle-s3` 不连 MQTT，因此固件在 WiFi 连上后调用：

```http
POST /api/v1/device/activate
Content-Type: application/json

{"device_id":"cam-0001","activation_token":"<NVS prov/activation>","fw_version":"1.0.0","model":"smart-bottle-s3"}
```

- 后台只存 token 的 HMAC-SHA256，不存明文；校验通过后 `pending → active`。
- 幂等：设备每次重启都可调用；`disabled/retired` 返回 403。
- 激活失败重试 3 次（间隔 3 s），串口日志只打印 `device_id` 与状态，不打印 token。
- 其他直连 MQTT 的型号也可由首条 `hello/status/heartbeat` 触发 `active`。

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
| `prov` | `mqtt_user` / `mqtt_pass` | 一机一密；camera 固件预留，不连 MQTT |
| `prov` | `mqtt_uri` | MQTT WebSocket 地址 |
| `prov` | `api_base` | 激活回调的 HTTP 根地址 |
| `prov` | `activation` | 激活 token（= 设备 MQTT 密码；NVS key 上限 15 字符） |

NVS key 最长 15 字符，故 token 键名是 `activation` 而不是 `activation_token`。

## 固件行为

实现见 `tools/hardware_lab/firmware/smart-bottle-s3/sketch.ino`：

- 启动读 NVS `wifi`、`prov`；`wifi` 为空才回落 `secrets.h`（原型兜底），再没有则
  SoftAP `s3cam-posture` / `posture1234` / `192.168.4.1`。
- WiFi 已连接且 `prov/device_id` 存在时，后台任务调用激活接口（不阻塞摄像头启动）。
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

统一走 `tools/provision`，不再手工拼 esptool：

```bash
# 后台建任务 + 导出本地任务文件
python3 tools/provision/create_task.py --device-id cam-0001 --model smart-bottle-s3

# 整片烧录 + 读回校验 + 回传结果
python3 tools/provision/flash_device.py --task-file ~/.config/smart-bottle/tasks/<id>.json \
  --port /dev/cu.usbmodem1101 --backup ~/backups/cam-0001-16MB.bin
```

研发只写 app：

```bash
python3 tools/provision/dev_flash.py --device-id dev-mac-01 --port /dev/cu.usbmodem1101
```

产线批量、技能边界与排障见 `.claude/skills/flash-device/SKILL.md`。型号参数在
`tools/provision/manifests/smart-bottle-s3.json`：16 MB、`default_16MB.csv`、NVS
`0x9000/0x5000`、app `0x10000`。

固件单独编译：

```bash
cd tools/hardware_lab/firmware/smart-bottle-s3 && bash build.sh
```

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
| 真机整片烧录 + 激活 | 待实测（需要在板子上执行，不自动跑） |
| 手机 BLE 扫描 → 写入 → 设备重启 | 待真机实测（iOS 模拟器无 BLE 外设） |

## 已知边界

- 广播常开，BLE 层没有配对/加密：附近的人也能连上并写入 WiFi。Demo 阶段可接受；
  正式化建议加“按键进入配网 N 分钟”窗口、BLE passkey。
- 认领码是“知道 device_id + 登录账号”即可申请的弱证明；强证明可接订单/购买邮箱或
  BLE 近场令牌（方案 §10）。
- 设备只支持 2.4G；5G SSID 会连不上并回到配网模式。
- `RESET` 只清 NVS WiFi；如果固件仍带 `secrets.h`，重启后会回落到烧录 SSID。
- 目前公网入口是 HTTP 8080；启用 HTTPS/TLS 后再开 Secure Boot/Flash Encryption。
