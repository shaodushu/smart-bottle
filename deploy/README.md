# deploy

Mosquitto + FastAPI + Next.js 的 Docker Compose 部署。

## 首次部署

```bash
cd /Users/baymax/Code/smart-bottle/deploy
cp .env.example .env
# 编辑 .env：SECRET_KEY、ADMIN_PASSWORD、MQTT_PASSWORD、MQTT_DEVICE_PASSWORD、
# PUBLIC_BASE_URL、MQTT_PUBLIC_HOST、ADMIN_ORIGINS
./scripts/gen_mqtt_passwd.sh
docker compose --env-file .env up -d --build
docker compose ps
```

- 对外入口：网关 `:8080`（管理后台 + `/api` + 固件下载同源 + MQTT WebSocket `/mqtt`）；MQTT TCP `:1883`；admin 的 `:3000` 只绑 `127.0.0.1`。
- `PUBLIC_BASE_URL` 必须填设备可达的地址（公网 IP/域名）；它用于固件签名下载 URL。
- `MQTT_PUBLIC_HOST` 用于管理后台「设备接入」页展示；Compose 内部的 `MQTT_HOST=mosquitto` 只是后端连接 broker 用。
- `MQTT_WS_PUBLIC_URL` 用于 1883 被拦截时的 WebSocket 入口，例如 `ws://<PUBLIC_HOST>:8080/mqtt`。
- `ADMIN_ORIGINS` 要包含浏览器实际访问管理后台的 Origin，例如 `http://<PUBLIC_HOST>:8080`（本机调试再加 `http://localhost:3000`）。

## 密钥

- `.env` 和 `mosquitto/passwd` 均被 gitignore；不要提交。
- `gen_mqtt_passwd.sh` 拒绝 `CHANGE_ME` 占位密码。
- 修改 MQTT 密码后：编辑 `.env` → 重新运行脚本 → `docker compose up -d --force-recreate mosquitto backend`。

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

- `sb-mosquitto` unhealthy：确认 `mosquitto/passwd` 存在、权限可读；`docker logs sb-mosquitto`；healthcheck 使用 `$SYS/broker/version`，ACL 已放行 backend。
- 设备连不上 broker：检查安全组 1883、`MQTT_DEVICE_PASSWORD`、client_id 是否等于 device_id。
- 管理后台 502：后端是否 healthy；`docker logs sb-backend`。
- 固件下载失败：`PUBLIC_BASE_URL` 是否设备可达；签名 URL 是否过期（30min）。
- SQLite 锁：确认只跑一个 backend 实例/worker。

产品化安全清单见 [`../docs/device-management/security.md`](../docs/device-management/security.md)。
