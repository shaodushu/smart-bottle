# 安全边界

## Demo 已做

- 管理员账号：env 种子邮箱（`ADMIN_EMAIL`、`ADMIN_EMAILS`）+ 邮箱验证码登录（复用 App 的 `email_codes`，`purpose=admin_login`，限频/限次/单次使用）；5 次失败锁定 15 分钟；不再保存/校验密码。多个管理员共享同一后台权限。
- 管理员会话：服务端不透明 token，DB 只存 SHA-256；HttpOnly + SameSite=Lax Cookie；12h 过期；退出即撤销。
- CSRF：写操作要求会话绑定的 `X-CSRF-Token` + Origin 白名单；不启用 CORS。
- 管理端 API 全部要求 Cookie；固件上传限制大小/扩展名/magic/版本唯一。
- 设备固件下载使用短时签名 URL，绑定固件、任务与设备；30 分钟过期。
- App 账号：邮箱验证码免密登录，未注册邮箱首次登录自动建号（随机昵称/头像）；验证码 HMAC 落库、限频、限次；不保存可用密码。
- App 会话：服务端不透明 Bearer token，DB 只存 SHA-256；30 天固定过期；登出/禁用可撤销。
- 设备归属：`user_devices` 一机一主；App 所有 `device_id` 接口校验归属，别人的设备返回与不存在相同的 404；业务历史按 `bound_at` 过滤，换主后看不到前任数据。
- 设备绑定：需要管理端下发的绑定码，绑定/解绑即轮换，防止抢注。
- MQTT：关闭匿名；dynsec 下 `backend`/`device`/`app-user` 三个角色；设备只能访问自己 `client_id` 的命名空间；App 每用户独立客户端，`%u` 只放行本人 topic 前缀。
- 审计：管理员登录、设备改名、绑定码轮换、固件上传/删除、部署创建/重试/取消、App 用户禁用/启用/撤会话/解绑。
- 日志脱敏下载 token；Docker 关闭 uvicorn access log。

## Demo 明确不提供

- 明文 HTTP/MQTT（含 `ws://` WebSocket），凭证可被链路观察。
- 共享 MQTT 设备账号：知道密码的设备可伪造 client_id 冒充其他设备，或造成 client-id 抢占。
- 绑定码明文存储：DB/管理端可读即能绑定；绑定成功与解绑都会轮换，泄露窗口有限（见 [accounts.md](accounts.md)）。
- App 本地会话明文存 SharedPreferences；正式化换 secure storage。
- MQTT 密码是账号级而非会话级：登出不吊销，改密/重置/禁用才轮换。
- 多管理员共享同一后台权限、无 RBAC/SSO/MFA。
- 无固件签名/安全启动校验；SHA-256 只保证完整性，不保证来源。
- 无分布式限流/WAF；SQLite 单后端实例。
- 下载 token 仍是 bearer secret；短 TTL + no-store 降低风险。

## 产品化清单

1. HTTPS（443）+ 域名备案；MQTT over TLS（8883）。
2. 每设备唯一凭证（动态安全插件/EMQX HTTP 认证）或 mTLS；禁用共享设备账号。
3. 固件签名清单 + 安全启动 + Flash 加密；设备端校验签名。
4. Postgres + 多后端实例；MQTT 订阅共享；会话/限流集中化。
5. 管理端 WAF/来源 IP 限制；登录 MFA；RBAC 与操作审计留存。
6. 备份：SQLite/固件卷/ broker 持久化卷；例行恢复演练。
7. 安全组只开放必要端口；管理端 3000 尽量限制办公网来源。
8. 绑定码改 hash + 一次性展示；App 会话迁移到 secure storage。

## 密钥管理

- `SECRET_KEY`、`MQTT_CREDENTIAL_SECRET`、`MQTT_PASSWORD`、`MQTT_DEVICE_PASSWORD`、`MQTT_DYNSEC_ADMIN_PASSWORD`、`MOSQUITTO_DYNSEC_PASSWORD`、`SMTP_PASSWORD` 只放 `deploy/.env`（gitignored）或密钥管理服务。管理员登录邮箱（`ADMIN_EMAIL`、`ADMIN_EMAILS`）与 SMTP 发信密码的邮箱是管理员身份边界，同样按敏感配置管理。
- `mosquitto_data` 卷里的 `dynamic-security.json` 属高敏感持久化状态，备份与转移按密钥处理。
- `MQTT_CREDENTIAL_SECRET` 轮换会让所有 App 用户 MQTT 密码失效（App 重登即刷新）；`SECRET_KEY` 轮换同时失效管理员会话、下载 token 与回退派生的 MQTT 密码。
- 绝不把真实公网 IP/密码写进代码、README 或提交信息。
