# 安全边界

## Demo 已做

- 管理员账号：env 种子 + Argon2id 哈希；5 次失败锁定 15 分钟。
- 会话：服务端不透明 token，DB 只存 SHA-256；HttpOnly + SameSite=Lax Cookie；12h 过期；退出即撤销。
- CSRF：写操作要求会话绑定的 `X-CSRF-Token` + Origin 白名单；不启用 CORS。
- 管理端 API 全部要求 Cookie；固件上传限制大小/扩展名/magic/版本唯一。
- 设备固件下载使用短时签名 URL，绑定固件、任务与设备；30 分钟过期。
- MQTT：关闭匿名；backend/device/app 三账号；ACL 限制设备只能访问自己的 `client-id` 命名空间，App 只读 `smartbottle/v1/app/#`。
- App API：共享 `APP_API_TOKEN` bearer；未配置时关闭；设置/语音按 device_id 作用域，无账号体系。
- 审计：登录、设备改名、固件上传/删除、部署创建/重试/取消。
- 日志脱敏下载 token；Docker 关闭 uvicorn access log。

## Demo 明确不提供

- 明文 HTTP/MQTT（含 `ws://` WebSocket），凭证可被链路观察。
- 共享 MQTT 设备账号：知道密码的设备可伪造 client_id 冒充其他设备，或造成 client-id 抢占。
- 共享 App token 与 MQTT `app` 密码：会写进 App 构建参数，持有者可读所有设备的 app state；Demo 接受。
- 单管理员、无 RBAC/SSO/MFA。
- 无固件签名/安全启动校验；SHA-256 只保证完整性，不保证来源。
- 无分布式限流/WAF；SQLite 单后端实例。
- 下载 token 仍是 bearer secret；短 TTL + no-store 降低风险。

## 产品化清单

1. HTTPS（443）+ 域名备案；MQTT over TLS（8883）。
2. 每设备唯一凭证（动态安全插件/EMQX HTTP 认证）或 mTLS；禁用共享账号。
3. 固件签名清单 + 安全启动 + Flash 加密；设备端校验签名。
4. Postgres + 多后端实例；MQTT 订阅共享；会话/限流集中化。
5. 管理端 WAF/来源 IP 限制；登录 MFA；RBAC 与操作审计留存。
6. 备份：SQLite/固件卷/ broker 持久化卷；例行恢复演练。
7. 安全组只开放必要端口；管理端 3000 尽量限制办公网来源。

## 密钥管理

- `SECRET_KEY`、`ADMIN_PASSWORD`、`MQTT_PASSWORD`、`MQTT_DEVICE_PASSWORD`、`MQTT_APP_PASSWORD`、`APP_API_TOKEN` 只放 `deploy/.env`（gitignored）或密钥管理服务。
- `deploy/mosquitto/passwd` 由脚本生成，gitignored；只含哈希。
- 绝不把真实公网 IP/密码写进代码、README 或提交信息。
