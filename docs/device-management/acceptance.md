# 验收记录与清单

## 已实测（2026-12-08，账号体系）

分支 `feat/app-data-link`；本机 Compose（`sb-admin/sb-backend/sb-gateway/sb-mosquitto`）+ iOS 模拟器连真实服务，设备 `sim-dock-01`。

| 项 | 结果 |
| --- | --- |
| 后端 pytest | 47 passed |
| Flutter `analyze` / `test` | 无 issue / 49 项通过 |
| 验证码登录 + 自动注册 | 未配 SMTP 时验证码写 `docker logs sb-backend`（WARNING）；新邮箱首次登录自动建号并分配随机昵称/头像 |
| 登录 + 绑定 | 登录拿到每用户 MQTT 凭证；管理端设备详情取绑定码，绑定成功；重复绑定自己的设备幂等无需码 |
| 首页实时数据 | `/api/v1/app/bootstrap` 渲染；MQTT 订阅 `smartbottle/v1/app/u/{user_id}/sim-dock-01/state` 收到 retained 并随心跳更新 |
| 登出后重登 | 登出清空 `sb.auth.v1/sb.device.v1/sb.settings.v1/sb.voices.v1`，路由强制回登录页；重登**不恢复**绑定，需重新绑（自己的设备不再要绑定码） |
| 第二账号绑同设备 | `POST /app/devices/bind` → 409「设备已被其他账号绑定」；`user_devices` 仍只有首账号一行 |
| 第二账号订阅他人 topic | 用 B 的凭证订阅 A 的 `.../app/u/A/...#` → SUBACK 128（拒绝）；订阅 B 自己的前缀 SUBACK 0 但无 retained |
| paho 探针位置 | 探针在 `sb-backend` 容器内跑，broker 主机名必须是 `mosquitto`（`127.0.0.1` 会 ConnectionRefused） |

## 已实测（2026-12-06）

环境：macOS + Colima Docker；Mosquitto 2.1.4；后端 FastAPI 单 worker；Next.js 16.5 生产 standalone 容器。

| 项 | 结果 |
| --- | --- |
| 本地后端 pytest | 26 passed（含 app API / 业务事件 / 提醒调度；账号体系后已增至 48） |
| 管理后台 `npm run lint` | 通过 |
| 管理后台 `npm run build` | 通过（Next 16 standalone） |
| Docker Compose 四服务健康 | mosquitto/backend/admin/gateway 全部 healthy |
| 管理后台代理登录 + stats | 200，Cookie 正常下发 |
| 真实 MQTT 在线升级 | 设备 1.0.0 → 1.1.0 成功 |
| 离线设备补发 | 离线创建部署，重连后 1.1.0 → 1.2.0 成功 |
| 公网 WebSocket MQTT | 经 8080 网关 `/mqtt` 连接，1.0.0 → 1.2.0（含离线补发）成功 |
| SHA-256 失败 | 任务 failed（sha256_mismatch） |
| 失败重试 | attempt 2 成功到 1.3.0 |
| 生产管理后台 UI | 登录、总览、设备/详情、固件、部署、事件、审计、接入页无 console 错误 |
| Flutter App 回归 | `flutter analyze` 无问题，49 项测试通过（含 API 映射/错误处理/真实空态） |
| App 真实模式（本机 lab） | iOS 模拟器绑定 s3cam-posture-01：REST bootstrap、MQTT app state、测水质、抽查、喝水/坐姿/我的页均实时更新 |
| App 真实模式（腾讯云） | 公网 8080 + `ws://<PUBLIC_HOST>:8080/mqtt`；app state、REST、管理端 business 数据一致 |
| `scripts/e2e_app.py` | 本机与云端均 PASSED（设备上线 → 设置 → 测水质/坐姿 → 喝水/坐姿 → 提醒 → 管理端业务数据） |
| 管理端今日业务卡片 | 设备详情显示喝水/坐姿/提醒/最近水质与最近业务事件 |

## 验收清单

- [x] 设备在线信息：在线/离线、最后心跳、固件、RSSI、uptime、IP/SSID、空闲内存、当前任务
- [x] LWT 离线与重连恢复
- [x] 心跳历史与 90s 超时兜底
- [x] 固件上传、SHA-256、重复版本/内容拒绝、删除保护
- [x] 签名 URL 下载（无 Cookie/Header），绑定任务与设备
- [x] 远程升级：全部该型号 / 手选设备、仅在线、跳过当前版本
- [x] 离线 pending 任务上线补发
- [x] 进度（下载/校验/写入）与成功/失败结果
- [x] 失败重试、取消、进行中防御
- [x] 管理端登录、Session、CSRF、Origin、锁定
- [x] 事件与审计
- [x] Docker Compose 一键部署、持久化卷、健康检查
- [x] 设备模拟器与自动 E2E 脚本
- [x] App 账号：邮箱验证码免密登录、未注册自动建号（随机昵称/头像）、验证码限频限次、禁用账号拦截
- [x] 设备绑定码绑定、解绑、一机一主（第二账号 409）、换主后历史按 `bound_at` 隔离
- [x] 每用户 MQTT 凭证（dynsec `%u`），跨账号订阅被拒（SUBACK 128）
- [x] App API（bootstrap/喝水/水质/坐姿/提醒/设置/语音），Bearer 用户 token
- [x] App MQTT 只读 `smartbottle/v1/app/u/{user_id}/#`，不订阅设备 topic
- [x] 绑定/解绑/重登与 MQTT 重连、REST 兜底
- [x] 服务端提醒调度五道闸与设备回执
- [x] 管理端今日业务数据与最近业务事件
- [x] 本地 lab + 腾讯云公网 App 联调
- [ ] App 录音 / 后端音频文件上传下发（App 端尚未接入；真板侧 TTS 与预置 WAV 已能经 `/playurl` 播放）
- [x] 真机提醒播放与回执（bridge `--audio-url` → 真板 `/play` → `reminder spoken`，2026-12-12 实测）
- [x] 真机 TTS / 预置语音播放（bridge `--tts` / `--audio-clip-dir` → 真板 `/playurl` → `spoken`，2026-12-12 实测）
- [x] 真板音频 81 口并发与 slouch 即时播报（实验室 hook：`--slouch-remind` + 合成事件实测，2026-12-12）
- [x] 真机 HX711 称重 → 后台/App（bridge `--weight-url`，2026-12-12 实测 0→51 g 在 5 s 内同步）
- [x] 真机 TDS/ADS1115 → bridge → 后台/App（bridge `--tds-url`，2026-12-13 实测 2400 mV→668 ppm；`devices.tds_ppm`、`water_readings`、App 首页同步；未标定/未温补）
- [x] 去掉模拟设备与占位水质（后台仅真机 `s3cam-posture-01`；2026-12-12 当时 App 显示「水质未测」，2026-12-13 接 TDS 后显示 668 ppm）
- [x] 喝水检测状态机（`--drink-detect`，47 tests OK（含 TDS bridge）；端起/放回、轻瓶、`--drink-on-scale` 纯差值、`refill`、`away`、`--no-water` 已单测；本机真机不端起，固定启用 `--drink-on-scale`）
- [x] 真机物理喝水事件（2026-12-12：秤上 20 ml + 50 ml 落库，App 3 次/90 ml；空载 8.5 g 去皮为 0，容量 500 ml，剩余=当前秤重）
- [x] 真机固件直连 MQTT（2026-12-15 `bottle-0001` 固件 1.0.1：NVS 一机一密、`client_id=device_id`、`hello/status/heartbeat/LWT`；1.0.2 起心跳并入 HX711 `weight_g` 与 ADS1115 `tds_ppm`，实测后端/心跳/water_readings 同步；水温/浊度当前板无传感器）
- [ ] HTTPS / MQTT TLS / 每设备凭证（产品化）

## 复跑命令

```bash
# 后端
cd server && uv run ruff check app tests && uv run pytest -q

# 管理后台
cd admin && npm run lint && npm run build

# 全栈
docker compose -f deploy/compose.yaml --env-file deploy/.env up -d --build
docker compose -f deploy/compose.yaml ps

# 真实链路 E2E（含失败重试）
set -a; source deploy/.env; set +a
cd server && uv run python ../scripts/e2e_ota.py --api-base http://127.0.0.1:8080 --full

# App 数据 E2E（本机 lab；验证码登录，首次自动建号 + 管理端轮换绑定码；
# 云端把 host/port 换成 <PUBLIC_HOST>:8080 并加 --mqtt-transport websockets）
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 \
  --email e2e-app@test.dev --email-code "$APP_EMAIL_CODE" \
  --admin-email "$ADMIN_EMAIL" --admin-code "$ADMIN_CODE" --timeout 90

# Flutter
cd .. && flutter pub get && flutter analyze && flutter test

# 设备模拟器 / 坐姿
cd tools/device_sim && uv run python -m unittest discover -s tests -v
cd tools/posture_lab && .venv/bin/python -m pytest -q
```
