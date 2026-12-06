# 验收记录与清单

## 已实测（2026-12-06）

环境：macOS + Colima Docker；Mosquitto 2.1.4；后端 FastAPI 单 worker；Next.js 16.5 生产 standalone 容器。

| 项 | 结果 |
| --- | --- |
| 本地后端 pytest | 26 passed（含 app API / 业务事件 / 提醒调度） |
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
| Flutter App 回归 | `flutter analyze` 无问题，25 项测试通过（含 API 映射/错误处理） |
| App 真实模式（本机 lab） | iOS 模拟器绑定 demo-dock-01：REST bootstrap、MQTT app state、测水质、抽查、喝水/坐姿/提醒页均实时更新 |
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
- [x] App API（bootstrap/喝水/水质/坐姿/提醒/设置/语音）与共享 token
- [x] App MQTT 只读 `smartbottle/v1/app/#`，不订阅设备 topic
- [x] 设备选择/手输 ID 绑定、解绑、MQTT 重连与 REST 兜底
- [x] 服务端提醒调度五道闸与设备回执
- [x] 管理端今日业务数据与最近业务事件
- [x] 本地 lab + 腾讯云公网 App 联调
- [ ] 真实录音/TTS/音频下发（仍 Mock）
- [ ] 真机 ESP32 固件联调（本期只交付协议与模拟器）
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

# App 数据 E2E（本机 lab；云端把 host/port 换成 <PUBLIC_HOST>:8080 并加 --mqtt-transport websockets）
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 --timeout 90

# Flutter
cd .. && flutter pub get && flutter analyze && flutter test

# 设备模拟器 / 坐姿
cd tools/device_sim && uv run python -m unittest discover -s tests -v
cd tools/posture_lab && .venv/bin/python -m pytest -q
```
