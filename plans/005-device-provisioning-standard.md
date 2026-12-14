# 005 — 设备接入与产线烧录标准流程

- **Status**: IN PROGRESS（P1/P2 垂直切片已实现，P3/P4 待排期）
- **日期**: 2026-12-14
- **范围**: `server/`、`admin/`、`tools/provision/`（新增）、固件 `tools/hardware_lab/firmware/`、`deploy/`、`.claude/skills/`（烧录技能）
- **执行记录（2026-12-14）**:
  - 后端：`ProvisioningTask` + admin/station/activate 接口、dynsec 一机一密、MQTT allowlist、邮件认领码（TTL/冷却/小时上限/尝试上限）、App 认领与绑定/解绑改造、管理端状态/重发/吊销。
  - 工具：`create_task.py` / `flash_device.py` / `dev_flash.py` / `flash_station.py` + `smart-bottle-s3` manifest；NVS `prov` 镜像生成与读回校验。
  - 固件：`smart-bottle-s3` 读取 `prov` NVS，WiFi 连上后异步调用 `/api/v1/device/activate`。
  - App：添加设备改为「配网 → 激活 → 邮件认领码绑定」，旧绑定码保留。
  - 测试：后端 58 项、Flutter 64 项通过；固件编译通过；真机烧录/激活待实测。
  - 部署（2026-12-14）：main `6c01a3d` 已部署腾讯云 175.24.165.179；服务器 `.env` 增加 `DEVICE_AUTO_REGISTER=false`、`STATION_API_KEYS`、`CLAIM_CODE_*`；`provisioning_tasks` 表与新列自动迁移；公网冒烟通过（station 无 Key 401 / 有效 Key 404、activate 422、admin provisioning 401）；Android release APK 重建（57.5 MB）。
  - 型号命名（2026-12-14）：`camera-stream-s3` → `smart-bottle-s3`（项目名 smart-bottle + S3），App/管理端显示「喝一杯水」；生产无该型号存量，无需数据迁移。
  - 生产清理（2026-12-14）：删除 5 台模拟设备及关联心跳/事件/OTA/固件/审计测试数据；生产 `MQTT_DEVICE_PASSWORD` 置空并删除共享 `device` dynsec 客户端；管理端「设备接入」页改为真机流程，移除模拟器入口。
  - 管理端接入流程（2026-12-14）：`GET /api/v1/admin/provisioning/tasks` 任务列表（状态/搜索/分页，不返回密钥）；「设备接入」页新增「新建设备接入任务」表单、任务状态表与工位烧录命令弹窗；设备列表新增接入状态列/筛选。Playwright 实测创建任务、列表刷新与命令弹窗，0 console 错误。
  - 工位配对认证（2026-12-15）：新增 `stations` 表与 `/api/v1/station/pair/*`、`/api/v1/admin/provisioning/stations*`；管理端「设备接入」页新增「工位」卡片（同意/拒绝/吊销，4 秒轮询待确认请求）；CLI 无工位凭证时自动发起配对并在管理员同意后把 token 写入 `station.toml`（0600），服务端只存 SHA-256，令牌可吊销；旧 `STATION_API_KEYS` 保留兼容。
  - 未做：批次包/批次表、批次列表与标签、desk-dock-s3 manifest、签名 OTA、TLS/安全启动。
- **依据**: 2026-12-14 现状代码审计；业界通用做法（AWS IoT Core Fleet Provisioning、Azure IoT DPS、Matter commissioning、ESP-IDF 安全与量产指南）；用户决策「产线批量 + 研发自用」
- **目标**: 把「设备先接入、后台后发码」改为业界标准的「工厂注入身份 → 云端预登记 → 用户认领 → 配网 → 签名 OTA」，同时保留研发快速迭代体验

## 1. 现状与问题

当前流程（device-first）：

- 所有设备共用 MQTT 账号 `device` / `MQTT_DEVICE_PASSWORD`，dynsec 只用 `%c` 限定 topic（`server/app/services/mqtt_admin.py` `broker_setup_commands`）。
- 任意设备首条消息触发 `get_or_create_device`，自动建设备记录并生成绑定码（`server/app/services/device_service.py:70`）。
- 管理端没有创建设备的接口（`server/app/api/admin/devices.py` 只有列表/详情/轮换绑定码/改名），所以绑定码必然晚于设备上线。
- OTA 只有 SHA-256 完整性校验，没有固件镜像签名（`docs/device-management/firmware-ota.md:34`）。
- 项目已知风险已记录在 `docs/device-management/security.md`（共享设备账号、绑定码明文、无安全启动）。

由此产生的问题：

1. 知道共享密码即可伪造 `client_id` 冒充设备、抢占设备 ID、把自己注册进后台；
2. 真设备未上线前，其 ID 可能被抢注，用户绑定到假设备；
3. 陌生/未授权设备直接出现在设备列表，没有 pending/active 状态；
4. 设备接入后没有"用户申请 + 邮件下发一次性认领码"的流程，现有绑定码由后台展示/人工转录，无法证明邮箱归属；
5. 首次烧录无工厂身份注入，量产批次不可追溯。

## 2. 业界标准流程与本项目映射

| 阶段 | 业界做法 | 本项目落点 | 现状 |
| --- | --- | --- | --- |
| Identity Provisioning | 工厂为每台设备注入唯一密钥/证书（eFuse/安全元件/加密 NVS） | 后台预建 + 一机一密写入 NVS | ❌ 共享密码 + secrets.h |
| Device Registry | 云端预先登记设备身份，只接受注册表内设备 | `devices` 表 + allowlist + `pending/active` | ❌ 自动注册 |
| Claim | 设备联网后用户申请，后台把一次性认领码发到账户邮箱，绑定即作废 | 设备 active 后 App 申请，邮件下发认领码；不随设备出厂 | ⚠️ 需新增申请/邮件流程 |
| Commissioning | BLE/SoftAP 写 Wi-Fi，设备用自己身份连云 | 现有 BLE 配网（`docs/device-management/provisioning.md`） | ✅ 基本具备 |
| Lifecycle | 签名 OTA、A/B 回滚、灰度、吊销、RMA | 现有 OTA 骨架 + 签名/吊销补齐 | ⚠️ 无签名/吊销 |

自建 App + 云的消费产品，**不要求 Matter**；Matter 只解决跨生态互通。标准最小集 = 每设备身份 + 预登记 + 认领流程 + BLE 配网 + 签名 OTA。

## 3. 目标架构

### 3.1 设备身份

- `device_id`：3–64 位小写字母、数字、`_`、`-`（沿用 `normalize_device_id`）
- MQTT 认证：**username = device_id**，密码为每设备随机生成（32 hex），不再使用共享 `device` 账号
- 预建时后台通过 dynsec `$CONTROL` 创建客户端：参考 `DynsecAdmin.ensure_user`（`createClient` → `setClientPassword` → `enableClient`），角色 `device`，ACL 仍为 `smartbottle/v1/devices/%c/#`
- 设备端 `client_id = device_id`（dynsec `%c` 依赖）
- 身份写入 NVS（namespace `prov`）：`device_id` / `mqtt_uri` / `mqtt_user` / `mqtt_pass` / `api_base` / `activation`
- 量产构建禁止 `secrets.h` 回退；研发构建保留回退

设备状态机：

```
pending（后台预建，未上线）
  → active（首次 MQTT 上报，身份已验证）
  → bound（App 用 claim code 绑定）
  → disabled / retired（吊销、RMA、报废）
```

状态变化写 `device_events`（`provisioned` / `activated` / `revoked`），并进入审计。

### 3.2 认领码（邮件下发，不随设备出厂）

- 设备/包装只印 `device_id`（SN）或指向 `device_id` 的二维码；**不含认领码**
- 流程：
  1. 设备连上 Wi-Fi 并让后台确认在线（直连 MQTT 的设备看首条 `status`/`hello`；smart-bottle-s3 见 §6.3 激活回调）
  2. 用户在 App 输入/扫描 `device_id`，点击"获取认领码"
  3. 后台校验：设备存在、已激活/在线、未被绑定；生成一次性认领码
  4. 后台把认领码发到**当前登录账户的邮箱**（复用邮件服务）
  5. 用户在 App 输入认领码 → 绑定成功
- 认领码：TTL 10 分钟、一次性、绑定/过期即作废；重发受冷却与小时上限限制
- 只在已登录账户（邮箱验证码登录）发起；不向未登录邮箱发送
- 存储：只存 hash + 过期时间 + 尝试次数（替代现有明文 `bind_code`；迁移期保留旧字段兼容）
- 统一错误：设备不存在/未激活/已绑定不区分，防枚举；按用户/IP/设备限速
- claim code 只用于归属，**不能**当 MQTT 密码使用
- 防抢注边界：知道 `device_id` 不足以绑定，但"任何登录用户 + 账户邮箱"仍可先到先得；强证明见 §10 风险

### 3.3 配网

- 沿用现有 BLE 配网协议（`docs/device-management/provisioning.md`），不改
- 设备联网后用 NVS 里的设备身份直连 MQTT（cloud 走 `ws://<host>:8080/mqtt`，同网段可走 `mqtt://<lan>:1883`）
- 配网失败不回滚账号绑定（现状保留）

### 3.4 OTA 与生命周期

- 保留现有：管理端上传固件 → 创建部署 → 签名下载 URL（30 min）→ 设备边下边算 SHA-256 → 失败不切分区
- P3 增加：
  - 固件镜像 Ed25519 签名，设备内置公钥校验（OTA 指令携带签名）
  - 防降级：`fw_version` + 每型号最低版本
  - 远程吊销设备凭证（dynsec `disableClient`）
  - RMA/换新流程（旧身份 retired，新身份预建）

### 3.5 安全基线（P3）

- ESP32-S3：Secure Boot v2 + Flash Encryption（release 模式）+ NVS 加密 + 关闭 JTAG/串口调试
- 密钥在后台/KMS 生成；产线按台拉取，明文不落盘；批次包一次一密/加密导出
- 需要 TLS 的边界：管理端/工位下载批次包、后续 MQTT over TLS；当前公网入口是 HTTP 8080，作为 P3 前置
- 一次性 eFuse 操作不可逆：先在 1–3 台试点板上验证，再进量产批次

## 4. 工作流

### 4.1 研发自用（快）

目标：一条命令完成编译 + 烧录 + 身份写入，保留串口调试。

```bash
python tools/provision/dev_flash.py --device-id dev-mac-01 --port /dev/cu.usbmodem*
# 1) 调管理端 API 预建 dev 设备（幂等）拿身份，或读本地 dev 配置
# 2) pio run（复用现有构建）
# 3) esptool 只写 app 分区 0x10000（保留 bootloader/分区/WiFi NVS）
# 4) 写/更新 NVS prov 身份
# 5) 打印串口监听命令
```

- dev 设备 ID 用 `dev-<name>` 前缀，单独批次，便于筛选/清理
- 实验室后端可开 `DEVICE_AUTO_REGISTER=true`；**生产默认关闭**
- 仍需完整重烧时，复用 `.claude/skills/start-hardware/SKILL.md` 的四镜像流程
- `secrets.h` 回退仅在研发构建启用（`PRODUCTION_BUILD` 未定义时）

### 4.2 产线批量（稳）

```text
后台                                工位（本地脚本）                     设备
────                                ────────────────                     ────
上传/粘贴 SN 清单                    读批次包/扫码取 SN                    USB
批量预建（含 dynsec client）   →     整片烧录（bootloader+分区+app+NVS）
生成一次性批次包（加密）             读回校验（SHA 比对）
                                    打印标签（device_id/SN QR，无认领码）
接收烧录结果（API Key 鉴权）←        回传结果（批次/工位/操作员）
```

工位脚本 `tools/provision/flash_station.py`：

- 模式：`--batch <file>` 批量 / `--sn <device_id>` 单台 / `--reflash` 重工
- 整片烧录一次 `write-flash` 完成，沿用现有偏移与参数（`start-hardware` 技能）
- 逐台写 NVS 身份；写后 `read-flash` 读回比对
- 标签模板输出：CSV + 可选 QR/PDF（device_id/SN、型号、固件版本；不含认领码）
- 结果回传：成功/失败、错误码、固件版本、SHA-256、时间；幂等键 `(batch_id, device_id)`
- 断网缓存批次包，恢复后补传；失败可单台重试
- 产线功能测试（可选）：上电后等待 `active` 状态或串口心跳，作为 PASS 条件

### 4.3 技能化：后台提交 → 本地任务脚本 → 接入硬件

烧录流程固化为技能 `.claude/skills/flash-device/SKILL.md`（user-invocable），首选链路：

```text
管理端/API 提交初始信息
  POST /api/v1/admin/provisioning/tasks
  {device_id, model, wifi_ssid?, wifi_pass?, firmware_version?}
        │  后台预建 Device + dynsec client + 生成一机一密
        ▼
技能 flash-device（Claude/用户触发）
  python tools/provision/flash_device.py --task <id> --api-base <url> --port <serial>
        │  1 拉取任务（X-Station-Key）或读本地任务文件
        │  2 校验 SN/型号/串口，确认目标设备
        │  3 按 manifest 构建固件（pio 命令）
        │  4 生成 NVS 镜像（prov 身份 + camera 的 wifi）
        │  5 esptool 烧录（整片或只写 app）并读回校验
        │  6 回传结果 POST /api/v1/station/provisioning/tasks/{id}/result
        ▼
接入硬件就绪
```

技能输入与边界：

- 输入：`task_id`（后台）或本地任务文件、串口、是否整片/只写 app、是否 `--dry-run`
- **认领码不进入任务/批次包/标签**：设备上线后由用户在 App 申请、后台邮件下发（见 §3.2）
- 步骤：前置检查（API 可达、串口识别、camera 首次烧录前 16MB 备份、下载模式）→ 拉任务 → 构建 → 生成 NVS → 烧录 → 读回校验 → 回传 → 输出摘要（成功/失败、device_id、固件版本、下一步）
- 硬边界：
  - 不打印 MQTT 密码 / claim code / WiFi 密码
  - 单工位串行，不并发烧录；SN 与任务不一致立即停止
  - 失败最多重试 2 次，仍失败则回传并停止
  - Secure Boot / Flash Encryption / eFuse 操作**不在技能默认路径**，需单独确认后执行
  - 后台不可达时降级读本地任务文件（由管理员导出），不自动编造身份
- 产物：串口日志、临时 NVS 镜像（烧后删除）、结果记录；不提交任何密钥

smart-bottle-s3 首版行为（2026-12-14 确认目标）：

- 整片烧录 bootloader + 分区表 + boot_app0 + app + NVS（16MB 布局）
- NVS 写入两个命名空间：`wifi`（SSID/PASS，任务可选携带，用于工位/实验室联网）与 `prov`（device_id / mqtt_uri / mqtt_user / mqtt_pass / api_base / activation，身份与激活回调）
- 该固件本身不连 MQTT：产线验收看 `/status`、WiFi 连接与 NVS 读回；`devices.active` 由激活回调（§6.3）或 `sb-sim bridge` 触发
- desk-dock-s3 等直连 MQTT 的固件使用同一技能与任务契约，manifest 不同

## 5. 数据模型与接口

### 5.1 数据模型（`server/app/db/models.py`）

`devices` 新增：

- `status`: `pending|active|bound|disabled|retired`（默认 `pending`）
- `batch_id`（FK `device_batches.id`，可空）
- `provisioned_at` / `activated_at`
- `factory_meta`（JSON：工位、操作员、固件版本，可选）
- `claim_code_hash` / `claim_code_expires_at` / `claim_code_sent_at` / `claim_code_attempts`（邮件认领码；替代现有明文 `bind_code`/`bind_code_set_at`，迁移期保留旧字段兼容）

新表：

- `device_batches`: `id, name, model, total, status, created_by_id, created_at, package_sha256, notes`
- `device_flash_records`: `id, batch_id, device_id, station_id, fw_version, result, error, created_at`
- `device_events` 新增类型：`provisioned` / `activated` / `revoked`

`user_devices`（归属表）不变；绑定/解绑逻辑不变。

### 5.2 管理端 API（`server/app/api/admin/`)

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/api/v1/admin/devices` | 单台预建：生成 device_id（或指定）、一机一密；创建 dynsec client；返回身份（仅本次，不含认领码） |
| POST | `/api/v1/admin/device-batches` | 上传/粘贴 SN 清单批量预建（幂等） |
| GET | `/api/v1/admin/device-batches/{id}` | 批次状态、已烧录/已激活统计 |
| POST | `/api/v1/admin/device-batches/{id}/package` | 生成一次性批次包（加密/签名 URL，TTL 可配） |
| POST | `/api/v1/admin/provisioning/tasks` | 单台烧录任务：提交初始信息（device_id/model/可选 WiFi），预建身份并返回 `task_id` |
| GET | `/api/v1/station/provisioning/tasks/{id}` | 工位拉取任务（身份 + 固件要求，`X-Station-Key` 鉴权） |
| POST | `/api/v1/station/provisioning/tasks/{id}/result` | 工位回传烧录结果（幂等） |
| POST | `/api/v1/admin/devices/{id}/claim-code/resend` | 运营触发重发认领码（不展示明文，审计） |
| POST | `/api/v1/admin/devices/{id}/revoke` | 吊销：dynsec `disableClient`，状态 `disabled`，审计 |
| POST | `/api/v1/station/batches/{id}/results` | 工位回传烧录结果（`X-Station-Key` 鉴权） |
| GET | `/api/v1/station/batches/{id}` | 工位拉取批次元数据（可选） |

保留现有：`GET /devices`、`GET /devices/{id}`、`PATCH /devices/{id}`；`POST /devices/{id}/bind-code` 迁移期保留（旧流程），新流程不再由管理端展示认领码，改为用户申请 + 邮件下发。

批次包内容（每行一台）：`device_id, model, mqtt_username, mqtt_password, nvs_offset, nvs_image_sha256`。包本身加密（AES-GCM，密钥在工位配置/环境变量），下载用一次性 token。**认领码不进入批次包/标签/任务**，由用户在设备上线后申请、后台邮件下发。

### 5.3 MQTT 与消息处理

- `server/app/mqtt/handlers.py`：删除/关闭自动建；未知 `device_id` 的消息**丢弃 + 告警 + 指标**，不再 `get_or_create_device`
- 新增配置：
  - `DEVICE_AUTO_REGISTER=false`（默认；lab 可开）
  - `STATION_API_KEYS`（工位 API Key，逗号分隔）
  - `PROVISIONING_PACKAGE_TTL_SECONDS`（默认 3600）
  - `LEGACY_DEVICE_ACCOUNT=true`（迁移期兼容共享 `device` 账号，重复）
- `server/app/services/mqtt_admin.py` 新增 `ensure_device(device_id, password)`：`createClient`（role=device）→ `setClientPassword` → `enableClient`；`deleteClient`/`disable` 用于吊销
- 设备首次 `status`/`hello` 上报：若记录存在且 `pending` → `active`；若不存在 → 丢弃（日志 + 审计）
- Open/closed 关系：`devices.status` 与 `online` 独立，`active` 不代表已绑定

### 5.4 App 认领接口（`server/app/api/app/`）

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/api/v1/app/devices/{device_id}/claim-code` | 已登录用户申请认领码：校验设备 `active`/在线且未绑定；生成一次性码并发到账户邮箱；返回 202；受冷却/小时上限限制 |
| POST | `/api/v1/app/devices/bind` | 现有绑定接口：`{device_id, code}`；校验 hash/TTL/尝试次数，成功后归属并作废认领码 |

- 复用 `server/app/services/email_service.py`（与登录验证码同一 SMTP）；SMTP 未配置时只写 WARNING 日志（lab）
- 配置：`CLAIM_CODE_TTL_SECONDS=600`、`CLAIM_CODE_COOLDOWN_SECONDS=60`、`CLAIM_CODE_HOURLY_LIMIT=5`、`CLAIM_CODE_MAX_ATTEMPTS=5`
- 管理端不再展示认领码；仅保留"重新发送"操作并记审计
- 设备离线/未激活/已绑定统一返回同一错误（防枚举），错误文案不暴露具体原因
- 防抢注强证明（待确认）：购买邮箱/订单绑定，或 App 在 BLE 配网时从设备读取一次性近场令牌

## 6. 固件改动

### 6.1 desk-dock-s3（后续直连 MQTT 型号）

- 新增 `Preferences` 读取：`prov/device_id`、`prov/mqtt_uri`、`prov/mqtt_user`、`prov/mqtt_pass`
- 启动顺序：NVS → `secrets.h`（仅研发构建）→ 无身份则进串口/BLE 配网模式并报错，不连 MQTT
- MQTT `client_id = device_id`，用户名/密码取 NVS
- 编译开关：`-DPRODUCTION_BUILD` 关闭 `secrets.h` 回退与调试输出
- 串口启动日志打印 `device_id`、固件版本、连接目标（不打印密码）

### 6.2 NVS 布局与烧录参数（按型号 manifest）

首批目标 **smart-bottle-s3**（2026-12-14 确认）：

| 项 | 值 |
| --- | --- |
| Flash | 16 MB，`default_16MB.csv` |
| bootloader / 分区表 / boot_app0 | `0x0` / `0x8000` / `0xe000` |
| app | `0x10000`（日常只写这一块） |
| NVS | `0x9000`，大小 `0x5000`（`default_16MB.csv` 实测；`0x6000` 会覆盖 `otadata`） |
| 构建 | `cp sketch.ino src/main.cpp` 后 `uvx --from platformio pio run -d tools/hardware_lab/firmware/smart-bottle-s3 -e smart-bottle-s3` |
| 首次烧录 | 手动下载模式 + 16 MB 备份；四个镜像一次 `write-flash`；`--after watchdog-reset` |
| 日常 app 烧录 | `--before usb-reset`，只写 `0x10000` |

- NVS 命名空间：`wifi`（`ssid`/`pass`，固件实际使用）与 `prov`（`device_id`/`mqtt_uri`/`mqtt_user`/`mqtt_pass`/`api_base`/`activation`）
- 每型号提供 `tools/provision/manifests/<model>.json`：flash size、分区 CSV、nvs offset/size、镜像偏移、构建命令
- 生成方式：`nvs_partition_gen.py`（本机已有：`~/.platformio/packages/framework-espidf/components/nvs_flash/nvs_partition_generator/nvs_partition_gen.py`）
- desk-dock-s3 后续接入时沿用同一 manifest 结构；其真实板的分区/Flash 参数需在首台实机确认后再固化
- P3 开启 Flash Encryption 后，NVS 整体受保护；若需 NVS 独立加密，再引入 `nvs_keys` 分区（分区表需先行扩展）

### 6.3 板型覆盖说明

- `smart-bottle-s3`（首批）：本身不连 MQTT（走 `sb-sim bridge`）；固件使用 `wifi` NVS，`prov` 身份预留（见 4.3 / 6.2）
- camera 的"已连 Wi-Fi"判定：后台目前看不到（不连 MQTT）。推荐新增最小激活回调 `POST /api/v1/device/activate`（device_id + 一机一密签名/HMAC，HTTPS），设备连上 Wi-Fi 后调用并置 `active`；备选：App BLE 配网成功后上报 / `sb-sim bridge`。认领码申请依赖该状态
- `bottle-base-c3/s3`：`USE_WIFI_MQTT` 未实现，暂不涉及

### 6.4 OTA（P3）

- 固件内置 Ed25519 公钥；OTA 指令增加 `signature` 字段
- 校验顺序：下载 SHA-256 → 签名 → 版本/防降级 → 写分区
- 后端签名私钥只在服务器/KMS；发布流程对每个固件文件签名并记录
- 模拟器 `tools/device_sim` 同步实现校验与失败用例

## 7. 工具与命令

新增目录：

```text
tools/provision/
├── common.py                # 批次包解码、NVS 镜像生成、esptool 封装、读回校验
├── dev_flash.py             # 研发一条龙
├── flash_station.py         # 产线工位
└── manifests/
    ├── smart-bottle-s3.json   # 首批（16MB 布局）
    └── desk-dock-s3.json       # 后续型号（参数待实机确认）
```

约定：

- 工位配置（API base、station key、串口、manifest）放 `~/.config/smart-bottle/station.toml`（600），不入库
- 批次包与日志不得打印 MQTT 密码/claim code
- `--dry-run` 只解析批次与身份、不操作串口，供 CI/联调用
- 脚本退出码：0 成功、2 参数错误、3 串口/烧录失败、4 校验失败、5 回传失败

## 8. 分阶段实施

### P1 研发自用（0.5–1 天）

改动：

- 后端：`devices` 加 `status`/claim 字段；`POST /admin/devices` 预建（含 dynsec client）；`handlers.py` allowlist（`DEVICE_AUTO_REGISTER=false`）；App 认领码申请 + 邮件下发接口（§5.4）
- 固件：desk-dock-s3 读取 NVS `prov`（保留 `secrets.h` 回退）；smart-bottle-s3 支持写入 `wifi` + `prov`（身份预留）与 Wi-Fi 连接后的激活回调（§6.3）
- 工具：`dev_flash.py`、`flash_device.py`（先支持 `--task-file` 本地任务文件）、`.claude/skills/flash-device/`
- 迁移：现有 5 台设备标记 `active`，保留共享账号兼容期

验收：

- 未预建设备的消息被丢弃并告警（单测 + 实机）
- `dev_flash.py` 烧录后设备上线为 `active`，App 可绑定
- 设备未 `active` 时申请认领码被拒（统一错误）；`active` 后邮件收到一次性码，绑定成功、码作废
- 现有 5 台设备不受影响

### P2 产线 MVP（1–2 天）

改动：

- 后端：批次表/接口、批次包生成、工位结果回传、认领码邮件模板与重发（申请入口在 App）；单台任务接口 `POST /admin/provisioning/tasks` + 工位拉取/回传
- 工具：`flash_station.py`、`flash_device.py` 切到 `--task-id`（后台拉任务）、NVS 镜像生成、标签 CSV、读回校验
- 技能：`flash-device` 固化「后台任务 → 构建 → 烧录 → 校验 → 回传」流程，包含 camera 首次备份/下载模式/失败重试边界
- 管理端：批次列表/导出（最简页面或复用管理端表格）
- 文档：`docs/device-management/provisioning.md` 增加产线/研发两节

验收：

- 3–10 台（首件 + 小批）整片烧录；camera 以 `/status` 可访问 + WiFi 已连 + 激活回调成功 + NVS 读回为 PASS
- 标签只有 device_id/SN；App 申请认领码（邮件）→ 输入绑定成功，码一次性作废
- 拔网/重复烧录/失败重试幂等；结果可在管理端查询

### 首批范围裁剪（smart-bottle-s3，2026-12-14 确认）

- 首批产线只烧 `smart-bottle-s3`；desk-dock-s3 的一机一密 NVS 作为后续型号接入
- camera 固件不连 MQTT：烧录只保证固件/NVS/WiFi；`prov` 身份预留，`devices.active` 由激活回调（推荐）或 `sb-sim bridge` 触发；认领码必须等 `active` 后才能申请
- 技能与脚本首版只实现 smart-bottle-s3 manifest；desk-dock-s3 manifest 留接口，待实机确认 Flash/分区参数

### P3 安全加固（2–3 天，含试点）

- Secure Boot v2 + Flash Encryption + 关闭调试（试点板验证后再量产）
- OTA 镜像签名与防降级（后端 + 固件 + 模拟器）
- 设备吊销接口 + 管理端操作
- 认领码风控：异常申请/绑定告警与审计（可选）
- 管理端/批次包/TLS（域名 + 证书）作为工位下载前置

验收：

- 篡改固件 OTA 失败且不切分区
- 吊销后设备无法重连；新凭证换发流程可用
- 试点板读保护生效（`espefuse summary` 验证，不打印密钥）

### P4 生命周期（可选）

- RMA/换新、报废；批次/设备报表；设备健康度；合规材料（ETSI EN 303 645 / EU CRA）

## 9. 迁移与兼容

1. **先上后端**（allowlist + `LEGACY_DEVICE_ACCOUNT=true`），把现有 5 台标记 `active`，旧设备继续用共享账号
2. 研发/产线设备走新身份；固件逐步切换 `username=device_id`
3. 全量切换完成后关闭 `LEGACY_DEVICE_ACCOUNT`，删除共享 `device` dynsec 客户端
4. 回滚：保留 `DEVICE_AUTO_REGISTER` 开关与旧镜像；批次包/预建记录只增不删
5. 旧绑定码：迁移期保留现有值用于旧流程；新流程不再预生成，设备 `active` 后由用户申请

## 10. 风险与开放问题

| 项 | 说明 | 处理 |
| --- | --- | --- |
| 首批板型/型号 | 已确认 smart-bottle-s3（不连 MQTT，`prov` 身份预留） | desk-dock 量产前补 manifest 与固件 NVS |
| 标签形式 | 标签打印机 / CSV | 待确认；先输出 CSV，QR 后续 |
| 工位系统 | Mac / Windows | 脚本需兼容串口枚举差异 |
| TLS 域名 | 当前公网 HTTP 8080 | P3 前置；否则批次包必须加密 |
| Secure Boot 不可逆 | eFuse 烧写不可回退 | 试点 1–3 台先验证 |
| NVS 加密复杂度 | `nvs_keys` 分区需改分区表 | P3 再评估，先用 Flash Encryption 整片保护 |
| 密钥管理 | 产线拿到明文身份 | 批次包加密 + 一次性下载 + 审计 |
| 认领码存储 | 邮件下发后无需管理端展示 | 只存 hash + TTL；迁移期兼容旧字段 |
| 认领归属证明 | 只凭 device_id + 账户邮箱申请，任何登录用户可能先绑 | 购买邮箱/订单绑定或 BLE 近场令牌；在线 + 限速 |
| SMTP 依赖 | 邮件发不出用户拿不到认领码 | 复用 email_service；监控/重试/管理端重发；lab 可日志降级 |
| camera 在线判定 | 不连 MQTT，后台无法知道已连 Wi-Fi | 新增激活回调（推荐）或 bridge/App 上报 |
| 研发回退泄露 | `secrets.h` 进入量产 | `PRODUCTION_BUILD` + CI 检查 ELF 字符串 |

## 11. 验证与测试

- 后端单测：allowlist 丢弃、预建幂等、批次包生成/解码、结果回传幂等、吊销后拒绝
- 认领码：未 `active` 拒绝、邮件发送（mock SMTP）、TTL/一次性/尝试上限/冷却、绑定后作废、防枚举错误一致
- 激活回调：签名校验、重复调用幂等、`pending → active` 状态迁移
- 集成：lab compose 起后端 + 模拟器；`DEVICE_AUTO_REGISTER=false`，预建后模拟器以 WS 上线
- 工位：`flash_station.py --dry-run` 解析批次；真机小批 3–10 台
- 固件：串口日志、NVS 读回、`esptool verify-flash`、上电自动上线
- App：绑定/解绑/换主、旧码失效
- 机械命令：
  - `cd server && uv run pytest`
  - `flutter analyze && flutter test`
  - `python tools/provision/flash_station.py --dry-run --batch <sample>`

## 12. 与现有文档的关系

- `docs/device-management/provisioning.md`：BLE 配网（保留，新增产线/研发章节）
- `docs/device-management/mqtt-contract.md`：设备 MQTT 协议（用户名规则需更新）
- `docs/device-management/security.md`：SEC-01 每设备凭证、固件签名、安全启动落为本方案 P3
- `docs/device-management/accounts.md`：认领码改为「上线后申请 + 邮件下发」，补 TTL/限流/作废规则
- `.claude/skills/flash-device/SKILL.md`：烧录技能（按本方案 4.3 创建，当前仅设计）
- `plans/005` 本文件为设计与实施计划；执行后再回写 docs 当前态

## 13. 待确认项（开工前）

已确认：首批目标硬件为 `smart-bottle-s3`（2026-12-14）。

1. 认领码发给谁：当前登录账户邮箱（简单）还是下单/购买邮箱（防抢注更强）
2. 认领码 TTL / 重发冷却 / 尝试上限（默认 10 分钟 / 60 秒 / 5 次）
3. camera 的在线判定：新增激活回调（推荐）/ App BLE 上报 / bridge
4. 标签输出形式（仅 device_id/SN；CSV / QR 打印 / 两者）
5. 工位电脑系统（macOS / Windows）
6. 是否接受 P3 再做 TLS（影响批次包下载方式）
