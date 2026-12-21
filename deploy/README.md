# deploy

Mosquitto + FastAPI + Next.js 的 Docker Compose 部署。

## 首次部署

```bash
cd /Users/baymax/Code/smart-bottle/deploy
cp .env.example .env
# 编辑 .env：SECRET_KEY、ADMIN_EMAIL、MQTT_PASSWORD、MQTT_DEVICE_PASSWORD、
# MOSQUITTO_DYNSEC_PASSWORD（= MQTT_DYNSEC_ADMIN_PASSWORD，≥12 字符）、
# PUBLIC_BASE_URL、MQTT_PUBLIC_HOST、ADMIN_ORIGINS、SMTP_*（可选）
# 额外管理员邮箱写入 ADMIN_EMAILS（逗号分隔），或容器内 python -m app.cli add-admin
docker compose --env-file .env up -d --build
docker compose ps
```

- 对外入口：网关 `:8080`（管理后台 + `/api` + 固件下载同源 + MQTT WebSocket `/mqtt`）；MQTT TCP `:1883`；admin 的 `:3000` 只绑 `127.0.0.1`。
- `PUBLIC_BASE_URL` 必须填设备可达的地址（公网 IP/域名）；它用于固件签名下载 URL。
- `MQTT_PUBLIC_HOST` 用于管理后台「设备接入」页展示；Compose 内部的 `MQTT_HOST=mosquitto` 只是后端连接 broker 用。
- `MQTT_WS_PUBLIC_URL` 用于 1883 被拦截时的 WebSocket 入口，例如 `ws://<PUBLIC_HOST>:8080/mqtt`。
- `ADMIN_ORIGINS` 要包含浏览器实际访问管理后台的 Origin，例如 `http://<PUBLIC_HOST>:8080`（本机调试再加 `http://localhost:3000`）。

## 局域网真机联调

`compose.lab.yaml` 只把 `mosquitto`、`admin`、`gateway` 绑到 `127.0.0.1`，适合本机模拟。
需要真实手机/ESP32 通过局域网访问后端时，叠加 `compose.lan.yaml`（仅把网关暴露到
`0.0.0.0:${PUBLIC_PORT:-8080}`，broker 和 admin 仍只绑本机）：

```bash
# deploy/.env 改为开发机 LAN IP
# PUBLIC_BASE_URL=http://<LAN_IP>:8080
# MQTT_PUBLIC_HOST=<LAN_IP>
# MQTT_WS_PUBLIC_URL=ws://<LAN_IP>:8080/mqtt
NGINX_IMAGE=docker.m.daocloud.io/library/nginx:alpine \
  docker compose -f compose.yaml -f compose.lab.yaml -f compose.lan.yaml \
  --env-file .env up -d backend gateway
```

说明：`PUBLIC_BASE_URL` / `MQTT_WS_PUBLIC_URL` 在 station 拉取任务时写入设备 NVS；修改后需重新创建
烧录任务并烧录。若本机没有 `nginx:alpine` 标签而只有 `docker.m.daocloud.io/library/nginx:alpine`，
请像上面一样显式设置 `NGINX_IMAGE`，避免 Compose 联网拉取失败。

## MQTT 账号与 dynsec

broker 不再使用静态 `passwd`/`acl` 文件，改为 Mosquitto dynamic-security 插件：

- **首启**：镜像看到 `MOSQUITTO_DYNSEC_PASSWORD`（≥12 字符）自动在 `mosquitto_data` 卷生成 `dynamic-security.json`，只建 `admin` 客户端。
- **后端启动**（`server/app/services/mqtt_admin.py`）用 `MQTT_DYNSEC_ADMIN_USERNAME/PASSWORD` 通过 `$CONTROL/dynamic-security/v1` 幂等创建：
  - `backend` 角色 + 客户端（`MQTT_USERNAME`/`MQTT_PASSWORD`）：读写设备 topics、清理旧 app retained、订阅 `$SYS/broker/version`；
  - `device` 角色 + 客户端（`MQTT_DEVICE_USERNAME/PASSWORD`）：`smartbottle/v1/devices/%c/#`，即 client_id 必须等于 device_id；
  - `app-user` 角色：只读 `smartbottle/v1/app/u/%u/#`。每个 App 账号在登录时创建同名客户端，密码由 `MQTT_CREDENTIAL_SECRET`（空则 `SECRET_KEY`）HMAC 派生，不落库。
- 遗留共享 `app` 客户端会在后端启动时被 `deleteClient`；旧 `smartbottle/v1/app/{device_id}/state` retained 消息也会被清空。
- healthcheck 用 dynsec `admin` 账号订阅 `$SYS/broker/version`，因此首启即可通过。

**从旧版本迁移**（已有 `mosquitto_data` 卷但只有静态 passwd）：

1. 备份 `mosquitto_data` 卷（见下文）。
2. 在 `.env` 填好 `MOSQUITTO_DYNSEC_PASSWORD`、`MQTT_DYNSEC_ADMIN_PASSWORD`、`MQTT_CREDENTIAL_SECRET`。
3. `docker compose down` 后删除旧的 `mosquitto_data` 卷（里面只有 retained 消息和静态用户名，dynsec 配置需重新生成）：`docker volume rm <项目>_mosquitto_data`。
4. `docker compose --env-file .env up -d --build`，等 `sb-mosquitto` healthy、后端日志出现 `dynsec 角色/客户端已就绪`。
5. 旧 `deploy/mosquitto/passwd`、`deploy/mosquitto/acl`、`deploy/scripts/gen_mqtt_passwd.sh` 已删除，可一并清理。

密码轮换：改 `.env` 里 `MQTT_PASSWORD`/`MQTT_DEVICE_PASSWORD` 后，需同步用 `$CONTROL` 或 `mosquitto_ctrl dynsec setClientPassword` 更新，再重启 backend。App 用户密码由 epoch 自动派生，无需手工处理。

## 密钥

- `.env` 被 gitignore；不要提交。
- dynsec 状态在 `mosquitto_data` 卷的 `dynamic-security.json`，不要单独 bind mount 单文件（插件用 rename 原子写，会断 inode）。
- 修改 MQTT 密码后：编辑 `.env` → 重启 mosquitto/backend，并按上文同步 dynsec 客户端密码。

## 更新

当前服务器部署目录是文件同步副本（仓库未配置 git 远端）。从开发机重新同步 `server/`、`admin/`、`deploy/` 后，在服务器 `deploy/` 目录执行：

```bash
docker compose --env-file .env up -d --build
```

数据库与固件在 `backend_data` 卷，Mosquitto 持久化在 `mosquitto_data` 卷。

## 备份

```bash
docker run --rm -v smart-bottle_backend_data:/data -v "$PWD":/backup alpine \
  tar czf /backup/backend-data-$(date +%F).tgz -C /data .
docker run --rm -v smart-bottle_mosquitto_data:/data -v "$PWD":/backup alpine \
  tar czf /backup/mosquitto-data-$(date +%F).tgz -C /data .
```

Volume 前缀以 `docker volume ls` 为准（项目名默认 `smart-bottle`）。

## 排障

- `sb-mosquitto` unhealthy：确认 `.env` 里 `MOSQUITTO_DYNSEC_PASSWORD` ≥12 字符且与 `MQTT_DYNSEC_ADMIN_PASSWORD` 一致；`docker logs sb-mosquitto`；healthcheck 用 dynsec `admin` 订阅 `$SYS/broker/version`。
- `dynamic-security.json` 报 `File is not readable`：卷属主需为 uid 1883（镜像 entrypoint 以 root 启动时会自动 chown）；不要用单文件 bind mount。
- 设备连不上 broker：检查安全组 1883、`MQTT_DEVICE_PASSWORD`、client_id 是否等于 device_id（`device` 角色用 `%c`）。
- App 拿不到 MQTT 凭证：后端日志若出现 `dynsec 同步失败`，检查 `MQTT_DYNSEC_ADMIN_*` 与 broker 可达性；`/api/v1/app/auth/login` 此时返回 `mqtt: null`，App 自动退回 REST 轮询。
- 管理后台 502：后端是否 healthy；`docker logs sb-backend`。
- 固件下载失败：`PUBLIC_BASE_URL` 是否设备可达；签名 URL 是否过期（30min）。
- SQLite 锁：确认只跑一个 backend 实例/worker。

产品化安全清单见 [`../docs/device-management/security.md`](../docs/device-management/security.md)。
