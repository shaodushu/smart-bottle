# 硬件模拟环境验收清单

> 状态标记：✅ 本机已实测；⚠️ 需人工；❌ 等真机/外设。

## 1. 本机自动化（P0）

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh up
curl -fsS http://127.0.0.1:8080/healthz
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}' | grep sb-
```

- [x] ✅ `sb-mosquitto/sb-backend/sb-admin/sb-gateway` healthy。
- [x] ✅ 8080/1883 只监听 `127.0.0.1`（`deploy/compose.lab.yaml`）。
- [x] ✅ `/healthz` 返回 ok。

### 1.1 双型号云端假设备

```bash
./tools/hardware_lab/scripts/lab.sh sim dock   # 终端 1
./tools/hardware_lab/scripts/lab.sh sim base   # 终端 2
./tools/hardware_lab/scripts/lab.sh status
```

- [x] ✅ `sim-dock-01` 在线，heartbeat 含 `weight_g/calibration_error_g`。
- [x] ✅ `sim-base-01` 在线，heartbeat 含 `water_temp_c/tds_ppm/turbidity_ntu/battery_pct`。
- [x] ✅ 后端 `devices` 表：`sim-dock-01 → esp32s3 / 412 g`，`sim-base-01 → esp32c3 / weight NULL`。
- [x] ✅ 设备详情/心跳历史可见水温、TDS、浊度、电量（legacy C3 profile）；重量/校准误差（基座）。

### 1.2 串口桥

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:samples/desk-dock-serial.jsonl \
  --replay-delay-ms 200 --hold \
  --jsonl ../hardware_lab/data/wokwi-dock.jsonl
```

- [x] ✅ MQTT 出现 `wokwi-dock-01`，`chip=esp32s3`，`weight_g=398`。
- [x] ✅ `lab/telemetry` 消息落到 JSONL；后端不订阅、不建设备行之外的业务表。
- [x] ✅ 收到 `ota/command` 时默认回报 `failed/ota_unsupported`（不会挂 30 分钟）。
- [x] ✅ 设备详情显示「设备信息与硬件状态」：水温/TDS（好中差标签）/浊度/电量/距离/重量/校准误差；下方有 TDS/浊度趋势图；心跳表含水质列。

### 1.3 OTA 回归

```bash
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-dock-01 --full
./tools/hardware_lab/scripts/lab.sh e2e --device-id e2e-base-01 --model bottle-base-c3 --full
```

- [x] ✅ 两次 `E2E PASSED`：在线升级、离线补发、SHA-256 失败、重试成功。
- [x] ✅ 对 `wokwi-dock-01` 下发 1.4.0：部署 `failed`，任务 `error_code=ota_unsupported`（串口桥不实现 OTA，预期行为）。

### 1.4 后端与姿态测试

```bash
cd server && uv run ruff check app tests && uv run pytest -q
cd ../tools/posture_lab && .venv/bin/python -m pytest -q
```

- [x] ✅ 后端 48 passed（含 app API / 业务事件 / 提醒调度；2026-12-08 账号体系后）。
- [x] ✅ posture_lab 11 passed（需本地 venv；无摄像头也可跑单测）。

### 1.5 App 数据联通

```bash
./tools/hardware_lab/scripts/lab.sh sim dock --demo-events
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 \
  --email e2e-app@test.dev --password "$APP_PASSWORD" --email-code "$APP_EMAIL_CODE" \
  --admin-password "$ADMIN_PASSWORD" --timeout 90
```

- [x] ✅ `e2e_app.py` 本机 PASSED：设备上线 → 设置 → 测水质/坐姿 → 喝水/坐姿 → 提醒 → 管理端业务数据。
- [x] ✅ 云端公网 8080 + `ws://<PUBLIC_HOST>:8080/mqtt` 同样 PASSED。
- [x] ✅ App 用登录返回的每用户 MQTT 凭证（dynsec `%u`）只读 `smartbottle/v1/app/u/{user_id}/#`；设备 topic 不暴露给 App，跨账号订阅被 broker 拒绝。
- [x] ✅ iOS 模拟器真实模式：登录→绑定→首页/喝水/水质/坐姿/提醒页读取服务端数据并实时更新。

### 1.6 模拟器自测

```bash
cd tools/device_sim
uv run python -m unittest discover -s tests -v
```

- [x] ✅ 9 passed：双模型 profile、SBJSON 解析、telemetry 包装、posture_lab 事件转正式 posture 记录。

## 2. Wokwi 网页验收（P1）

### 2.1 桌面基座

1. 打开 [Wokwi S3 项目](https://wokwi.com/projects/482635302091211777)，或导入 `firmware/desk-dock-s3/diagram.json` + `sketch.ino`；Library Manager 安装 `libraries.txt` 依赖。
2. 编译运行；Serial Monitor 115200。
3. 拖动 DS18B20/电位器/超声距离；HX711 用 Automation 场景设 load（或代码写死重量）。

- [ ] ⚠️ 串口出现 `SBJSON:{"type":"hello"...}`、telemetry/heartbeat。
- [ ] ⚠️ 电位器/温度/重量变化反映到 telemetry。
- [ ] ⚠️ 保存串口日志 → `lab.sh bridge --source file:...`；后端/App 出现 `wokwi-dock-01`。
- [ ] ⚠️ Wokwi 网页不能直连本机 MQTT；记录这是串口日志回放，不是实时设备。
- [ ] ⚠️ 不用 Wokwi CLI/CI（配额/token 不纳入）。

### 2.1.1 VS Code / CLI 实时链路

- [x] ✅ `wokwi_vscode/wokwi.toml` 含 `rfc2217ServerPort = 4000`；`wokwi-cli lint` 仅 2 个 unsupported-part info。
- [x] ✅ `wokwi_vscode/build.sh` PlatformIO 编译成功（无 `secrets.h`：RAM 7.6% / Flash 11.0%；有 `secrets.h` 直连版：RAM 15.4% / Flash 33.6%，均 SUCCESS）。
- [x] ✅ 固件直连链路（不经过模拟器）：用 device 凭证 + `ws://175.24.165.179:8080/mqtt`（paho 等价报文）发布 hello/status/heartbeat → 云端 `devices.wokwi-dock-01` 落库 `fw_version=0.2.0 / rssi_dbm=-58 / ssid=Wokwi-GUEST / ip=10.13.37.2`；订阅 `ota/command` + `command` SUBACK 均为 granted。
- [ ] ⚠️ Wokwi for VS Code：Start Simulator，串口应出现 `# wifi Wokwi-GUEST …`、`# direct MQTT connected`，后台/App 直接看到 `wokwi-dock-01` 实时在线（不再需要 bridge）。
- [ ] ⚠️ CLI 兜底：`WOKWI_CLI_TOKEN` + `run_cli.sh`；免费 5 分钟/月度配额，不能长期挂。当前 `~/.wokwi/user.tok` 是 VS Code license 而非 CI token，CLI 报 `API Error: Unauthorized`。
- [x] ✅ `sources.py` 用 pyserial `serial_for_url`，支持 `rfc2217://` 和普通 `/dev`。

### 2.2 真实 S3 接线/上板

- [x] ✅ 真实两块 S3：[`real-dock-s3-wiring.svg`](real-dock-s3-wiring.svg)、[`real-base-s3-wiring.svg`](real-base-s3-wiring.svg) / HTML 可打开；TBD 项明确。
- [x] ✅ 单一事实源：[`hardware-connection-manifest.yaml`](hardware-connection-manifest.yaml)；指南：[`real-hardware-guide.md`](real-hardware-guide.md)。
- [x] ✅ `firmware/bottle-base-s3` 已用 PlatformIO 编译成功（ESP32-S3，ADS1X15 2.6.2）。
- [ ] ⚠️ 真实上板按 guide 做 I2C 扫描/传感器/标定/App 验收；当前未上板。
- [ ] ⚠️ C3 仅 legacy，不作为真实路径。

## 3. 实物面包板（P2，等硬件）

按 `docs/obsidian/面包板验证方案.md` 接线，逐项打勾：

- [ ] ❌ 断电通断：GND 全通；5 V 未串到 3V3/GPIO。
- [ ] ❌ 上电 I2C 扫描：`0x48`（ADS1115）、`0x3C`（OLED）。
- [ ] ❌ DS18B20 室温读数；手握升温。
- [ ] ❌ TDS：1413 µS/cm 标准液单点标定；蒸馏水/盐水各读一组；记录 ADC/T/EC25/TDS。
- [ ] ❌ 浊度：清水/标准浊度液各读一组。
- [ ] ❌ 称重：HX711 去皮 + 100 g/500 g 线性与回零。
- [ ] ❌ 超声：不同液位/距离读数稳定。
- [ ] ❌ Wi-Fi/MQTT：设备在管理后台上线；心跳/重量正确。
- [ ] ❌ 摄像头：Mac `posture_lab` 先跑 10 人误报 ≤1 次/小时；ESP32-CAM MJPEG 到 App 留到真机。
- [ ] ❌ 固件 OTA：真实 flash 写入/回滚（本期未实现，仅 sb-sim 验证后端状态机）。

## 4. 明确未验证项

| 项 | 原因 |
| --- | --- |
| OV2640 成像 / FPC 接口 | Wokwi 不支持；无产品摄像头模组 |
| ADS1115 时序/量程 | Wokwi 无官方 part；等真板 |
| TDS/浊度探头精度、长期漂移 | 需真实液体与标定液 |
| HX711 机械结构/回零 | 需真实支架与砝码 |
| BLE 瓶底→基座 | 仓库无 BLE 桥接固件 |
| Wi-Fi RF/天线/功耗 | Wokwi/串口桥不覆盖 |
| 无线充 TX/RX、IP5306、MAX98357A | Wokwi 不支持；需硬件 |
| 真实 OTA flash/回滚 | 本期固件未实现 OTA |
| 立板摄像头几何/端侧 S3 推理 | 需产品机位与固件 |

## 5. 常见故障

| 现象 | 处理 |
| --- | --- |
| `docker compose` 拉 `nginx:alpine` 超时 | 本机 Docker Hub 不可达；`lab.sh` 已固定 `docker.m.daocloud.io` 镜像 |
| 端口 8080/1883/3000 被占 | `lsof -nP -iTCP:<port>` 查占用；停旧服务或临时改端口 |
| host 跑 E2E 连不上 broker | 必须 `MQTT_HOST=127.0.0.1`；`lab.sh e2e` 已处理 |
| bridge 设备刚上线又离线 | 同一 `device_id` 有两个进程（client_id 冲突）；一台设备只留一个进程 |
| Wokwi 网页不能访问本机 MQTT | 保存串口日志后用 `lab.sh bridge` 回放；或用 VS Code + `secrets.h` 直连云（方案 B） |
| Wokwi 串口没有 `SBJSON` | 波特率 115200；库是否安装；是否用对 sketch/diagram |
| 固件串口没有 `SBJSON` | 串口波特率 115200；库未安装 |
| 直连版串口无 `# direct MQTT connected` | 检查 `secrets.h` 的 `MQTT_URI`（`ws://…:8080/mqtt`）、`DEVICE_ID==client_id`、device 密码；Wi-Fi 需 `Wokwi-GUEST`/信道 6 |
| WS 握手 502 | 网关要求 `Sec-WebSocket-Protocol: mqtt`；esp-mqtt 默认带，手写客户端要显式加 |
| OTA 任务一直 pending | 设备 ID 与固件 model 不匹配；或设备不在线；看后端日志 |
