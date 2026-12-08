# App 账号体系

邮箱 + 密码的账号模型，绑定用户与设备，并把实时通道收敛到每用户独立 MQTT 凭证。业务接口见 [app-api.md](app-api.md)，broker 侧规则见 [mqtt-contract.md](mqtt-contract.md)。

## 账号模型

| 表 | 作用 | 关键字段 |
| --- | --- | --- |
| `app_users` | 账号 | `email`（小写唯一）、`password_hash`（Argon2id）、`display_name`、`is_active`、`failed_login_count`、`locked_until`、`last_login_at`、`mqtt_epoch` |
| `app_sessions` | 登录会话 | `token_hash`（sha256，唯一）、`created_at`、`last_seen_at`、`expires_at`、`revoked_at`、`ip_address`、`user_agent` |
| `user_devices` | 设备归属 | 复合主键 (`user_id`,`device_id`)；`device_id` 唯一（一机一主）；`bound_at` |
| `email_codes` | 邮箱验证码 | `email`、`purpose`（`register`/`reset`）、`code_hash`、`expires_at`、`attempts`、`consumed_at`、`requested_ip` |

- 邮箱统一 `strip().lower()` 后存储与比较；`@` 前后各至少一个非空白字符且含点。
- 密码至少 8 位、最多 128；Argon2id 哈希，校验走 `asyncio.to_thread`，不阻塞事件循环。
- `mqtt_epoch` 是 MQTT 密码的版本号：改密、重置、禁用、启用时 `+1`，登录响应里的 MQTT 密码按当前 epoch 重新派生。

## 会话

- 会话 token 是服务端生成的不透明随机串（`secrets.token_urlsafe(32)`），DB 只存 `sha256(token)`；明文只出现在登录响应，App 存本地。
- 有效期 `APP_SESSION_TTL_DAYS`（默认 30 天），`expires_at` 固定、不滑动；`last_seen_at` 每分钟最多刷新一次。
- 登出撤销当前会话；改密撤销**其他**会话；重置密码撤销**全部**会话；禁用账号撤销全部会话。
- 每小时 `RetentionWorker` 清理已过期或撤销超过 1 天的会话与验证码。

## 邮箱验证码

`POST /api/v1/app/auth/email-code` `{"email","purpose"}`。

- `register`：邮箱已注册 → 409「该邮箱已注册，请直接登录」；未注册 → 生成并发送。
- `reset`：恒定 200，账号存在才真正发信；不泄露邮箱是否存在。
- 频控：同一 `(email, purpose)` 60 秒冷却，1 小时最多 5 次，超出 429。
- 验证码 6 位数字，`HMAC-SHA256(credential_secret, "email:<code>")` 落库，默认 10 分钟有效，最多尝试 5 次，成功后标记 `consumed_at`。
- 发送通道：配置了 `SMTP_HOST` 走 SMTP（`SMTP_USE_SSL`/`SMTP_STARTTLS` 控制加密）；未配置或发送失败 → 写 `WARNING` 日志（含明文验证码），接口仍返回成功。演示环境直接在 `docker logs sb-backend` 里取码。
- 注册顺序：**先校验并消费验证码，再检查邮箱冲突**——防止用注册接口探测验证码是否正确。

## 登录与锁定

`POST /api/v1/app/auth/login` `{"email","password"}`。

- 成功：`failed_login_count` 清零、`locked_until` 置空、`last_login_at` 更新，返回 `AuthOut`。
- 失败：统一 401「邮箱或密码错误」；存在该邮箱时计数 `+1`，达到 `LOGIN_MAX_FAILURES`（5）锁定 `LOGIN_LOCK_MINUTES`（15）分钟，期间返回 429「登录失败次数过多，请稍后再试」。
- 禁用账号：密码正确也返回 403「账号已被禁用，请联系管理员」。
- 锁定与失败计数对 app 账号和管理员共用 `LOGIN_MAX_FAILURES`/`LOGIN_LOCK_MINUTES` 配置。

## 响应结构

`POST /auth/login`、`POST /auth/register` 返回：

```json
{
  "token": "<opaque session token>",
  "expires_at": "2027-01-07T12:00:00Z",
  "user": {"id": "uuid", "email": "a@b.com", "display_name": "小鱼", "created_at": "..."},
  "mqtt": {
    "url": "ws://YOUR_PUBLIC_HOST:8080/mqtt",
    "username": "<user_id>",
    "password": "<derived>",
    "topic_prefix": "smartbottle/v1/app/u/<user_id>"
  }
}
```

- `GET /me`、`PATCH /me` 返回同一结构，但 `token` 为空串（仍然有效的是请求头里的 token）。
- `POST /password`、`POST /password/reset` 只返回 `{"mqtt": {...}}`，用于刷新轮换后的 MQTT 密码。
- `MQTT_ENABLED=false` 或 dynsec 不可用时 `mqtt` 为 `null`，App 退回 REST 轮询；登录本身不失败。

## 每用户 MQTT 凭证

- MQTT 用户名 = `app_users.id`（uuid）；broker 里通过 dynsec 创建同名客户端。
- 密码 = `base64url(HMAC-SHA256(credential_secret, "mqtt:<user_id>:<epoch>"))[:32]`，**不落库**，任何持有 `SECRET_KEY` 的服务端都能重算。
- `credential_secret` 优先取 `MQTT_CREDENTIAL_SECRET`，为空回退 `SECRET_KEY`；轮换它会让所有 App 用户 MQTT 密码失效（重登即刷新）。
- 角色 `app-user` 只允许 `subscribePattern`/`publishClientReceive` `smartbottle/v1/app/u/%u/#`；`%u` 必须是独占的 topic 层级，所以 `user_id` 直接作为一层路径。
- 生命周期：
  - 登录/注册 → `createClient` + `setClientPassword` + `enableClient`（`ensure_user`，幂等）；
  - 改密/重置/启用 → epoch+1 后用新密码 `setClientPassword`（`ensure_user` 同时会 `enableClient`）；
  - 禁用 → `disableClient`（旧密码立即被 broker 拒绝，重新登录也会被 dynsec 拒绝直到启用）；
  - 登出**不**吊销 MQTT——密码是账号级的，不是会话级的。
- dynsec 调用失败只记 `WARNING`，不影响账号操作（`DynsecUnavailable` 被吞掉，返回 `mqtt: null`）。

## 设备绑定

绑定码是防抢注的凭证，只由管理端查看/轮换。

- 设备字段：`devices.bind_code`（明文）、`devices.bind_code_set_at`。格式 `xxxx-xxxx-xxxx`，字母表 `abcdefghjkmnpqrstuvwxyz23456789`（去掉易混字符），校验前统一去分隔符、转小写。
- 启动迁移：`ensure_device_bind_codes` 给 `bind_code IS NULL` 的历史设备批量生成。
- `POST /api/v1/app/devices/bind` `{"device_id","bind_code"}`：
  1. 设备不存在或码不匹配 → 404「设备不存在或绑定码错误」（两种情况不区分，防止枚举设备 ID）；
  2. 已属于当前账号 → 幂等成功，不要求码；
  3. 已被其他账号绑定 → 409「设备已被其他账号绑定」；
  4. 成功 → 写 `user_devices`、`DeviceEvent(type=bound)`、**立即轮换绑定码**、发布 app state。
- `DELETE /api/v1/app/devices/{device_id}`：删归属、写 `unbound` 事件、轮换绑定码、清除该用户的 retained state；设备业务数据（设置/语音/历史）保留，靠 `bound_at` 与下一个主人隔离。
- 管理端：`GET /api/v1/admin/devices/{id}` 返回 `owner`、`bind_code`、`bind_code_set_at`；`POST /api/v1/admin/devices/{id}/bind-code` 轮换并返回新码（审计 `device_bind_code_rotated`）。

**明文存储的边界**：绑定码要能被运营反复查看并口头/纸质交给用户，所以选择明文而非 hash。能读 DB 或管理端的人本就拥有高权限；绑定成功与解绑都会轮换，泄露窗口有限。正式化可改 hash + 一次性展示，代价是用户遗忘必须轮换。

## 管理端用户接口

前缀 `/api/v1/admin/users`，全部要求管理员 Cookie；写操作要求 CSRF。

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `""` | 分页列表，`q` 搜邮箱/昵称；含 `device_count` 与 `devices:[{id,name,online}]` |
| GET | `/{user_id}` | 详情 + `bindings`（含 `bound_at`）+ `active_sessions` |
| POST | `/{user_id}/disable` | 禁用：撤销全部会话、epoch+1、dynsec `disableClient`；审计 |
| POST | `/{user_id}/enable` | 启用：epoch+1、dynsec 新密码 + `enableClient`；审计 |
| POST | `/{user_id}/sessions/revoke` | 撤销全部会话（不影响 MQTT）；审计 |
| POST | `/{user_id}/devices/{device_id}/unbind` | 强制解绑：删归属、轮换绑定码、清 retained；审计 |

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
| `LOGIN_MAX_FAILURES` / `LOGIN_LOCK_MINUTES` | 5 / 15 | 失败锁定（App 与管理员共用） |
| `MQTT_CREDENTIAL_SECRET` | 空 | MQTT 密码派生密钥，空则用 `SECRET_KEY` |
| `MQTT_DYNSEC_ADMIN_USERNAME/PASSWORD` | `admin` / 空 | 后端操作 dynsec 的管理账号 |
| `MOSQUITTO_DYNSEC_PASSWORD` | — | broker 首启生成 dynsec 配置用（≥12 字符，与上一项一致） |
| `SMTP_*` | 空 | 验证码邮件；未配置则写日志 |
