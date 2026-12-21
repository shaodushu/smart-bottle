# 设备管理后台（Demo）

智能水杯 / 桌面健康助手的设备管理后台：设备在线信息、固件管理、MQTT 远程 OTA 升级。

- 后端：`server/`（FastAPI + SQLite + aiomqtt）
- 管理后台：`admin/`（Next.js 16 + Ant Design）
- 设备链路：Mosquitto MQTT；固件通过签名 URL 下载
- 设备模拟器：`tools/device_sim/`
- App 数据：`/api/v1/app`（Bearer 用户 token）+ 每用户 MQTT topic `smartbottle/v1/app/u/{user_id}/{device_id}/state`，见 [app-api.md](app-api.md) 与 [accounts.md](accounts.md)
- 真机接入：后台预建一机一密 → 产线/研发用 `tools/provision` 烧录 NVS → 用户 BLE 配网 → 设备激活 → App 申请邮件认领码绑定，见 [provisioning.md](provisioning.md) 与 `plans/005-device-provisioning-standard.md`
- 验证码邮件：`SMTP_*` 发信，正文为科幻手账风 HTML 模板（纯文本兜底 + 内嵌吉祥物图），见 [`../design/email-template.md`](../design/email-template.md)
- 部署：`deploy/compose.yaml`

> 本目录文档使用 `<PUBLIC_HOST>` 等占位符，不包含真实公网 IP、密码或飞书内部信息。

## 架构

```
ESP32 (desk dock)                        浏览器
  │  MQTT :1883（状态/心跳/OTA 指令/进度/结果）   │ http://<HOST>:8080
  ▼                                          ▼
Mosquitto ◄──────── MQTT ────────► FastAPI :8080 ◄── SQLite + 固件文件
  ▲                                   ▲        │
  │                                   │        └── 网关 :8080 ──> Next.js :3000
  └──────── HTTP 下载固件（签名 URL） ◄─┘
```

- 设备只连 MQTT；固件二进制通过 FastAPI 的短时签名 URL 下载，ESP-IDF 不需要额外 Header。
- 管理后台经 Next.js rewrite 把 `/api/*` 转发到后端，Cookie 同源；生产镜像构建时传 `API_PROXY_TARGET=http://backend:8080`。
- 在线判定：retained `status=online` + LWT offline + 30s 心跳 + 后端 90s 无消息兜底。
- OTA：指令不 retain；离线设备任务落库，上线/心跳/`ota/check` 时补发；`task_id + attempt` 幂等。

## 快速开始（Docker Compose）

前置：Docker + Compose。broker 用 Mosquitto dynamic-security 插件，无需静态 passwd 文件。

```bash
cd /Users/baymax/Code/smart-bottle
cp deploy/.env.example deploy/.env
# 编辑 deploy/.env：
#   SECRET_KEY / ADMIN_EMAIL / MQTT_PASSWORD
#   （实验室模拟器才设 MQTT_DEVICE_PASSWORD；生产留空）
#   MOSQUITTO_DYNSEC_PASSWORD（≥12 字符，首启自动生成 dynamic-security.json）
#   PUBLIC_BASE_URL / MQTT_PUBLIC_HOST / ADMIN_ORIGINS 改成设备可达地址
#   可选 SMTP_*（不配则验证码写服务端 WARNING 日志）

docker compose -f deploy/compose.yaml --env-file deploy/.env up -d --build
docker compose -f deploy/compose.yaml ps
```

入口：

- 管理后台：`http://<PUBLIC_HOST>:8080`（网关同源代理 `/api`；admin 的 3000 只绑本机）
- 健康检查：`http://<PUBLIC_HOST>:8080/healthz`
- MQTT：`mqtt://<PUBLIC_HOST>:1883`；若 1883 被安全组拦截，用 WebSocket `ws://<PUBLIC_HOST>:8080/mqtt`
- 本机调试可把 `<PUBLIC_HOST>` 设为 `127.0.0.1`。

## 本地开发（不使用 Compose）

1. 启动 Mosquitto（可用 Docker 只跑 broker）：

```bash
docker volume create sb-mosquitto-data
docker run -d --name sb-mosquitto -p 1883:1883 \
  -e MOSQUITTO_DYNSEC_PASSWORD='<≥12 字符的随机串>' \
  -v "$PWD/deploy/mosquitto/mosquitto.conf:/mosquitto/config/mosquitto.conf:ro" \
  -v sb-mosquitto-data:/mosquitto/data \
  eclipse-mosquitto:2
```

首次启动会用 `MOSQUITTO_DYNSEC_PASSWORD` 生成 `/mosquitto/data/dynamic-security.json`（只建 `admin` 用户）；后端启动时通过 `$CONTROL` 建角色、`backend`/`device` 客户端并维护每个 App 用户。

2. 后端：

```bash
cd server
set -a; source ../deploy/.env; set +a
# 本地覆盖：MQTT_HOST=127.0.0.1，DATABASE_URL=sqlite+aiosqlite:///./data/dev.db
uv run uvicorn app.main:app --host 127.0.0.1 --port 8080
```

3. 管理后台（本地开发；若 Compose 已占用 3000，用 gateway 8080 或改端口）：

```bash
cd admin
npm ci
API_PROXY_TARGET=http://127.0.0.1:8080 npm run dev
```

## 设备模拟器

```bash
cd tools/device_sim
uv sync
export MQTT_DEVICE_PASSWORD=...   # 与 deploy/.env 一致

uv run sb-sim make-firmware --version 1.1.0 --out /tmp/dummy-1.1.0.bin
uv run sb-sim run --device-id sim-dock-01 --model desk-dock-s3 --firmware 1.0.0 \
  --mqtt-host 127.0.0.1 --mqtt-port 1883 --mqtt-username device \
  --heartbeat-interval 5 --download-base-url http://127.0.0.1:8080
```

然后在管理后台上传 `/tmp/dummy-1.1.0.bin`，创建升级部署，观察进度到成功。完整自动验收：

```bash
set -a; source deploy/.env; set +a
cd server && uv run python ../scripts/e2e_ota.py --api-base http://127.0.0.1:8080 --full
```

## 目录

```
server/                 FastAPI 后端、SQLite、MQTT、OTA 状态机、pytest
admin/                  Next.js 管理后台
deploy/                 Compose、Mosquitto 配置、env 示例
tools/device_sim/       设备模拟器（paho-mqtt + httpx）
scripts/e2e_ota.py      真实 MQTT + HTTP 端到端验收
docs/device-management/ 协议、App/管理端 API、安全、验收文档
```

## 环境变量

| 变量 | 说明 |
| --- | --- |
| `SECRET_KEY` | 会话与下载签名密钥，至少 32 字节随机值 |
| `ADMIN_EMAIL` | 管理员登录邮箱（邮箱验证码登录）；留空回落 `SMTP_FROM` / `SMTP_USERNAME` |
| `ADMIN_EMAILS` | 额外管理员登录邮箱，逗号分隔；启动时幂等补建管理员行 |
| `ADMIN_USERNAME` / `ADMIN_DISPLAY_NAME` | 管理员内部标识（审计记录用）与显示名 |
| `ADMIN_ORIGINS` | 允许的管理后台 Origin，逗号分隔 |
| `COOKIE_SECURE` | Demo 明文 HTTP 为 false；HTTPS 后改 true |
| `PUBLIC_BASE_URL` | 设备可达的后端根地址，用于拼签名下载 URL |
| `MQTT_HOST` / `MQTT_PORT` | 后端连接 broker 的地址（Compose 内为 `mosquitto:1883`） |
| `MQTT_PUBLIC_HOST` / `MQTT_PUBLIC_PORT` | 设备侧 TCP 连接地址，用于接入说明页 |
| `MQTT_WS_PUBLIC_URL` | 设备侧 WebSocket 地址，例如 `ws://<PUBLIC_HOST>:8080/mqtt` |
| `MQTT_USERNAME` / `MQTT_PASSWORD` | 后端 MQTT 账号（dynsec `backend` 角色，可读写全部设备 topic） |
| `MQTT_DEVICE_USERNAME` / `MQTT_DEVICE_PASSWORD` | 旧共享设备账号，仅实验室/模拟器使用；生产留空，后端启动时会删除该 dynsec 客户端。新设备由后台写一机一密 |
| `DEVICE_AUTO_REGISTER` | 是否允许未知设备首条消息自动注册；生产默认 `false` |
| `STATION_API_KEYS` | 旧版工位共享 Key（逗号分隔，可选）；新工位走管理端配对 + 独立令牌（令牌存 hash 于 `stations` 表） |
| `CLAIM_CODE_TTL_SECONDS` / `CLAIM_CODE_COOLDOWN_SECONDS` / `CLAIM_CODE_HOURLY_LIMIT` / `CLAIM_CODE_MAX_ATTEMPTS` | 邮件认领码有效期 / 重发冷却 / 每小时上限 / 错误尝试上限 |
| `MOSQUITTO_DYNSEC_PASSWORD` | 首启生成 dynsec 配置用，≥12 字符 |
| `MQTT_DYNSEC_ADMIN_USERNAME` / `MQTT_DYNSEC_ADMIN_PASSWORD` | 后端调 `$CONTROL` 管理 dynsec 的账号 |
| `MQTT_CREDENTIAL_SECRET` | 派生每用户 MQTT 密码的密钥；留空回退 `SECRET_KEY` |
| `APP_SESSION_TTL_DAYS` | App 登录会话有效天数，默认 30 |
| `EMAIL_CODE_TTL_SECONDS` / `EMAIL_CODE_COOLDOWN_SECONDS` / `EMAIL_CODE_HOURLY_LIMIT` | 验证码有效期 / 重发冷却 / 每小时上限 |
| `SMTP_HOST` / `SMTP_PORT` / `SMTP_USERNAME` / `SMTP_PASSWORD` / `SMTP_FROM` / `SMTP_STARTTLS` | 验证码邮件；不配则写 WARNING 日志 |
| `DATABASE_URL` | `sqlite+aiosqlite:////data/app.db`（Docker） |
| `FIRMWARE_DIR` | `/data/firmware`（Docker） |
| `DEVICE_OFFLINE_AFTER_SECONDS` | 90s 无消息置离线 |
| `COMMAND_REPUBLISH_SECONDS` | 指令重发间隔，默认 120s |
| `TASK_TOTAL_TIMEOUT_SECONDS` | 进行中任务超时，默认 1800s |
| `MAX_FIRMWARE_BYTES` | 固件上限，默认 16 MiB |
| `ENABLE_DOCS` | 是否开放 `/docs`；Demo 服务器建议 false |

## Demo 简化与已知边界

- SQLite 单写者、单 uvicorn worker；表结构启动时 `create_all` 自动创建，未接 Alembic。正式化前补迁移与 Postgres。
- 设备接入已切到后台预建 + 每设备 dynsec 客户端；共享 `device` 账号只保留给本地实验室模拟器，生产置空 `MQTT_DEVICE_PASSWORD` 后会自动删除。
- App 侧已按账号隔离：Bearer 会话 + 设备归属校验 + 每用户 MQTT 凭证（dynsec `%u`）；App 本地 token 仍存 SharedPreferences 明文，正式化换安全存储。
- 明文 HTTP/MQTT；正式化 HTTPS、TLS MQTT、安全启动、限流/WAF。
- 固件 SHA-256 只保证完整性，不保证来源真实性；设备侧还应做安全启动/签名校验。
- 详见 [security.md](security.md)。
