# App 账号体系

邮箱验证码的免密账号模型：登录时邮箱未注册就自动创建账号，并随机分配昵称和头像；没有密码，也没有单独的注册流程。绑定用户与设备，并把实时通道收敛到每用户独立 MQTT 凭证。业务接口见 [app-api.md](app-api.md)，broker 侧规则见 [mqtt-contract.md](mqtt-contract.md)。

## 账号模型

| 表 | 作用 | 关键字段 |
| --- | --- | --- |
| `app_users` | 账号 | `email`（小写唯一）、`display_name`（随机昵称）、`avatar`（随机 emoji）、`is_active`、`last_login_at`、`mqtt_epoch`；`password_hash` 为历史列，免密账号写入空串 |
| `app_sessions` | 登录会话 | `token_hash`（sha256，唯一）、`created_at`、`last_seen_at`、`expires_at`、`revoked_at`、`ip_address`、`user_agent` |
| `user_devices` | 设备归属 | 复合主键 (`user_id`,`device_id`)；`device_id` 唯一（一机一主）；`bound_at` |
| `email_codes` | 邮箱验证码 | `email`、`purpose`（`login` App 登录、`admin_login` 管理员登录、`claim` 设备认领）、`code_hash`、`expires_at`、`attempts`、`consumed_at`、`requested_ip` |

- 邮箱统一 `strip().lower()` 后存储与比较；`@` 前后各至少一个非空白字符且含点。
- 新账号的昵称由形容词 + 名词随机组合（如「爱喝水的小水獭」），头像从一组 emoji 中随机取；App 不提供编辑入口。
- `mqtt_epoch` 是 MQTT 密码的版本号：禁用、启用时 `+1`，登录响应里的 MQTT 密码按当前 epoch 重新派生。

## 会话

- 会话 token 是服务端生成的不透明随机串（`secrets.token_urlsafe(32)`），DB 只存 `sha256(token)`；明文只出现在登录响应，App 存本地。
- 有效期 `APP_SESSION_TTL_DAYS`（默认 30 天），`expires_at` 固定、不滑动；`last_seen_at` 每分钟最多刷新一次。
- 登出撤销当前会话；禁用账号撤销全部会话。
- 每小时 `RetentionWorker` 清理已过期或撤销超过 1 天的会话与验证码。

## 邮箱验证码

`POST /api/v1/app/auth/email-code` `{"email"}`。

- 恒定 200：无论邮箱是否已注册都会生成验证码并尝试发信，不泄露账号是否存在。
- 频控：同一 `(email, login)` 60 秒冷却，1 小时最多 5 次，超出 429。
- 验证码 6 位数字，`HMAC-SHA256(credential_secret, "email:<code>")` 落库，默认 10 分钟有效，最多尝试 5 次，成功后标记 `consumed_at`。
- 发送通道：配置了 `SMTP_HOST` 走 SMTP（`SMTP_USE_SSL`/`SMTP_STARTTLS` 控制加密）；未配置或发送失败 → 写 `WARNING` 日志（含明文验证码），接口仍返回成功。演示环境直接在 `docker logs sb-backend` 里取码。
- 邮件内容：主题 `【喝一杯水】{登录|注册|重置密码|设备认领}验证码`，发件人显示名 `喝一杯水 <SMTP_FROM>`；正文为 `multipart/alternative`（纯文本兜底 + 科幻手账风 HTML 模板，吉祥物图以 `cid:mascot-cup` 内嵌，不依赖外链图片）。模板、预览方式与设计说明见 [`../design/email-template.md`](../design/email-template.md)。

## 验证码登录与自动注册

`POST /api/v1/app/auth/login` `{"email","code"}`。

1. 校验并消费 `purpose=login` 的验证码；不匹配/过期/次数用尽 → 422「验证码无效或已过期」。
2. 邮箱不存在 → **自动创建账号**，随机分配昵称与 `avatar`，响应 `is_new_user=true`。
3. 邮箱已存在 → 直接登录同一账号（`is_new_user=false`）。
4. 禁用账号 → 403「账号已被禁用，请联系管理员」。
5. 成功时更新 `last_login_at`，签发 `AuthOut`。

App 登录页只有邮箱 + 验证码两个输入；没有注册页、找回密码页或昵称编辑入口。`failed_login_count` / `locked_until` 字段保留但不再用于 App 验证码登录。

## 响应结构

`POST /auth/login` 返回：

```json
{
  "token": "<opaque session token>",
  "expires_at": "2027-01-07T12:00:00Z",
  "user": {
    "id": "uuid",
    "email": "a@b.com",
    "display_name": "爱喝水的小水獭",
    "avatar": "🦦",
    "created_at": "..."
  },
  "mqtt": {
    "url": "ws://YOUR_PUBLIC_HOST:8080/mqtt",
    "username": "<user_id>",
    "password": "<derived>",
    "topic_prefix": "smartbottle/v1/app/u/<user_id>"
  },
  "is_new_user": true
}
```

- `GET /me` 返回同一结构，但 `token` 为空串（仍然有效的是请求头里的 token）。
- `MQTT_ENABLED=false` 或 dynsec 不可用时 `mqtt` 为 `null`，App 退回 REST 轮询；登录本身不失败。

## 每用户 MQTT 凭证

- MQTT 用户名 = `app_users.id`（uuid）；broker 里通过 dynsec 创建同名客户端。
- 密码 = `base64url(HMAC-SHA256(credential_secret, "mqtt:<user_id>:<epoch>"))[:32]`，**不落库**，任何持有 `SECRET_KEY` 的服务端都能重算。
- `credential_secret` 优先取 `MQTT_CREDENTIAL_SECRET`，为空回退 `SECRET_KEY`；轮换它会让所有 App 用户 MQTT 密码失效（重登即刷新）。
- 角色 `app-user` 只允许 `subscribePattern`/`publishClientReceive` `smartbottle/v1/app/u/%u/#`；`%u` 必须是独占的 topic 层级，所以 `user_id` 直接作为一层路径。
- 生命周期：
  - 登录 → `createClient` + `setClientPassword` + `enableClient`（`ensure_user`，幂等）；
  - 启用 → epoch+1 后用新密码 `setClientPassword`（`ensure_user` 同时会 `enableClient`）；
  - 禁用 → `disableClient`（旧密码立即被 broker 拒绝，重新登录也会被 dynsec 拒绝直到启用）；
  - 登出**不**吊销 MQTT——密码是账号级的，不是会话级的。
- dynsec 调用失败只记 `WARNING`，不影响账号操作（`DynsecUnavailable` 被吞掉，返回 `mqtt: null`）。

## 设备绑定与认领

新设备（`claim_required=true`）使用**邮件认领码**，绑定码不再随设备出厂：

- 设备预建时写 `devices.status=pending`、`claim_required=true`；设备联网激活后变
  `active`。每设备 MQTT 密码为 32-hex 随机值，后台只存激活 token 的 HMAC。
- `POST /api/v1/app/devices/{device_id}/claim-code`（登录用户）：
  1. 设备不存在、未激活/未绑定状态 → 404「设备不存在或暂不可认领」；
  2. 已被任何账号绑定 → 409；
  3. 设备 `claim_required=false` → 409，提示改用旧绑定码；
  4. 冷却 60 秒、每小时最多 5 次、每次 TTL 10 分钟；
  5. 生成 6 位数字码，只存 HMAC-SHA256 + 过期时间 + 尝试次数，发送到当前账号邮箱。
- `POST /api/v1/app/devices/bind` `{"device_id","bind_code"}`：
  1. 设备不存在/停用/码错误 → 404「设备不存在或绑定码错误」（不区分，防枚举）；
  2. 已属于当前账号 → 幂等成功；
  3. 已被其他账号绑定 → 409；
  4. 新流程校验认领码 hash/TTL/尝试次数（最多 5 次）；旧流程校验明示绑定码；
  5. 成功 → 写 `user_devices`、`DeviceEvent(type=bound)`、`status=bound`、清空认领
     字段；新流程不再生成 `bind_code`。
- `DELETE /api/v1/app/devices/{device_id}`：删归属、写 `unbound`、`status=active`；
  新流程清空认领字段，旧流程轮换绑定码。
- 管理端：`GET /api/v1/admin/devices/{id}` 返回 `status/provisioned_at/activated_at/
  claim_required`；`POST /api/v1/admin/devices/{id}/claim-code/resend` 需传
  `{"email"}`，只对未绑定新设备、受同样的冷却/频率限制；`POST .../revoke` 置
  `disabled` 并 dynsec `disableClient`。均记审计。
- 旧设备（`claim_required=false`）继续用 `devices.bind_code` 明文 + 轮换逻辑：
  格式 `xxxx-xxxx-xxxx`，管理端可查看/轮换；启动迁移 `ensure_device_bind_codes`
  仍保留。

**明文存储的边界**：旧绑定码需要运营反复查看/口头转交，所以保留明文；新认领码只存
hash，明文仅在邮件里出现一次。两种方式都不能当 MQTT 密码使用。

## 管理端用户接口

前缀 `/api/v1/admin/users`，全部要求管理员 Cookie；写操作要求 CSRF。

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `""` | 分页列表，`q` 搜邮箱/昵称；含 `device_count` 与 `devices:[{id,name,online}]` |
| GET | `/{user_id}` | 详情 + `bindings`（含 `bound_at`）+ `active_sessions` |
| POST | `/{user_id}/disable` | 禁用：撤销全部会话、epoch+1、dynsec `disableClient`；审计 |
| POST | `/{user_id}/enable` | 启用：epoch+1、dynsec 新密码 + `enableClient`；审计 |
| POST | `/{user_id}/sessions/revoke` | 撤销全部会话（不影响 MQTT）；审计 |
| POST | `/{user_id}/devices/{device_id}/unbind` | 强制解绑：删归属、新流程清认领字段/旧流程轮换绑定码、设备回 `active`、清 retained；审计 |

## dynsec 运维

初始化与角色定义见 [../deploy/README.md](../../deploy/README.md) 和 `server/app/services/mqtt_admin.py`。

- **首启**：broker 看到 `MOSQUITTO_DYNSEC_PASSWORD`（≥12 字符）自动生成 `/mosquitto/data/dynamic-security.json`，只建 `admin` 客户端；配置必须落在 broker 可写的 `/mosquitto/data`（uid 1883），且用命名卷——插件用 rename 原子写，单文件 bind mount 会断 inode。
- **后端启动**：**先**在 lifespan 里调用 `ensure_broker_setup`（带退避重试），**再**构造并连接 `MqttService`——首启时 broker 只有 `admin` 账号，反序会直接 `not authorised`（code 135）。它幂等创建 `backend`/`device`/`app-user` 角色与客户端、`deleteClient app` 下线旧共享账号；旧 topic `smartbottle/v1/app/{device_id}/state` 的零长度 retained 清理是连上之后独立的后台任务。
- **控制协议**：发布 `$CONTROL/dynamic-security/v1`，体 `{"commands":[...]}`；响应在 `$CONTROL/dynamic-security/v1/response`，`responses` 与 commands 顺序一一对应。`correlationData` 不回显且响应广播给所有管理连接，因此**同一时刻只开一个控制连接**（模块级 `asyncio.Lock`）、一操作一连接、5 秒超时。
- **幂等错误**：`Role already exists`、`ACL with this topic already exists`、`Client already exists`、`Internal error`（重复 `addClientRole`）、`Client not found`、`Role not found` 均视为成功。
- **手工排障**：`mosquitto_ctrl dynsec listClients -h <host> -u admin -P <pwd>`；轮换平台账号密码用 `mosquitto_ctrl dynsec setClientPassword`，App 用户密码不要手工改（epoch 派生会覆盖）。
- **验证隔离（实测口径）**：在 `sb-backend` 容器内用 paho/aiomqtt 以某账号凭证订阅别人的 `smartbottle/v1/app/u/<他人>/#`，MQTT 3.1.1 **SUBACK 128 = 拒绝**、0 = 放行；容器内 broker 主机名是 `mosquitto`，连 `127.0.0.1:1883` 会 ConnectionRefused。用 `mosquitto_sub` 时拒绝表现为 `All subscription requests were denied`。

## 相关配置

| 变量 | 默认 | 说明 |
| --- | --- | --- |
| `APP_SESSION_TTL_DAYS` | 30 | 会话有效期 |
| `EMAIL_CODE_TTL_SECONDS` | 600 | 验证码有效期 |
| `EMAIL_CODE_COOLDOWN_SECONDS` | 60 | 同邮箱同用途发送间隔 |
| `EMAIL_CODE_HOURLY_LIMIT` | 5 | 每小时发送上限 |
| `ADMIN_EMAIL` | 空 | 管理员登录邮箱（与 `email_codes.purpose=admin_login` 一起用于后台登录）；留空回落 `SMTP_FROM` / `SMTP_USERNAME` |
| `ADMIN_EMAILS` | 空 | 额外管理员登录邮箱，逗号分隔；启动时幂等补建 `admin_users` 行，不覆盖/不解锁已有行 |
| `LOGIN_MAX_FAILURES` / `LOGIN_LOCK_MINUTES` | 5 / 15 | 管理员登录失败锁定（App 免密登录不使用） |
| `MQTT_CREDENTIAL_SECRET` | 空 | MQTT 密码派生密钥，空则用 `SECRET_KEY` |
| `MQTT_DYNSEC_ADMIN_USERNAME/PASSWORD` | `admin` / 空 | 后端操作 dynsec 的管理账号 |
| `MOSQUITTO_DYNSEC_PASSWORD` | — | broker 首启生成 dynsec 配置用（≥12 字符，与上一项一致） |
| `SMTP_*` | 空 | 验证码邮件；未配置则写日志 |
