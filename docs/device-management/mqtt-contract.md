# MQTT 与 OTA 协议契约

前缀：`smartbottle/v1/devices/{device_id}`。所有 topic 使用 QoS 1；除 `status`、`settings` 与 App state 外都不 retain。

设备 ID 规则：`^[a-z0-9][a-z0-9_-]{2,63}$`，同时作为 MQTT `client_id`。

## Topic

| Topic | 方向 | Retain | 说明 |
| --- | --- | --- | --- |
| `.../status` | 设备→后端 | 是 | 在线状态；LWT 为离线 |
| `.../heartbeat` | 设备→后端 | 否 | 30s 心跳与遥测 |
| `.../hello` | 设备→后端 | 否 | 首次/重连注册信息 |
| `.../ota/check` | 设备→后端 | 否 | 询问是否有待执行升级 |
| `.../ota/command` | 后端→设备 | 否 | 升级指令或取消指令 |
| `.../ota/progress` | 设备→后端 | 否 | 下载/校验/写入进度 |
| `.../ota/result` | 设备→后端 | 否 | 成功/失败结果 |
| `.../drink` | 设备→后端 | 否 | 喝水业务事件（drank/missed/refill/away） |
| `.../posture` | 设备→后端 | 否 | 坐姿记录（sim 或 posture_lab 桥） |
| `.../water` | 设备→后端 | 否 | 非命令触发的水质测量 |
| `.../reminder` | 设备→后端 | 否 | 提醒已播/跳过回执 |
| `.../command` | 后端→设备 | 否 | App 触发的测水质/坐姿抽查 |
| `.../command/result` | 设备→后端 | 否 | 命令结果 |
| `.../reminder/command` | 后端→设备 | 否 | 提醒调度指令 |
| `.../settings` | 后端→设备 | 是 | 设置与当前语音 ID（幂等，重连补发） |

指令绝对不能 retain：设备每次重连都会收到 retained 消息，导致重复安装。离线补发由后端数据库的 pending 任务负责。

## 连接顺序

1. 以 `client_id = device_id`、用户名 `device` 连接，配置 LWT（`status`，retained，QoS 1，offline payload）。
2. 等 CONNACK。
3. 订阅 `.../ota/command`，等 SUBACK。
4. 发布 retained `status online`。
5. 发布 `hello` 与 `ota/check`。
6. 每 30s 发布 `heartbeat`。

先订阅后上线，避免后端看到 online 立刻下发指令时设备还没订阅。若仍漏掉，后端每 120s 重发 `sent` 任务，设备用 `task_id + attempt` 去重。

## Payload

### status（retained）

```json
{
  "v": 1,
  "device_id": "sim-dock-01",
  "online": true,
  "model": "desk-dock-s3",
  "fw_version": "1.2.0",
  "ip": "192.168.1.23",
  "ssid": "home-wifi",
  "rssi_dbm": -55,
  "uptime_s": 12345,
  "ts": "2026-12-06T10:00:00Z"
}
```

LWT：

```json
{"v":1,"device_id":"sim-dock-01","online":false,"reason":"lwt"}
```

### heartbeat

```json
{
  "v": 1,
  "device_id": "sim-dock-01",
  "model": "desk-dock-s3",
  "fw_version": "1.2.0",
  "rssi_dbm": -55,
  "uptime_s": 12375,
  "free_heap_bytes": 142336,
  "ip": "192.168.1.23",
  "ssid": "home-wifi",
  "weight_g": 412,
  "calibration_error_g": 1.2,
  "distance_cm": 30.4,
  "ts": "2026-12-06T10:00:30Z"
}
```

检测底座示例（水质字段）：

```json
{
  "v": 1,
  "device_id": "sim-base-01",
  "model": "bottle-base-c3",
  "fw_version": "1.2.0",
  "rssi_dbm": -55,
  "uptime_s": 12375,
  "free_heap_bytes": 142336,
  "ip": "192.168.1.24",
  "ssid": "home-wifi",
  "water_temp_c": 25.1,
  "tds_ppm": 138,
  "turbidity_ntu": 0.8,
  "battery_pct": 86,
  "ts": "2026-12-06T10:00:30Z"
}
```

硬件状态字段（`water_temp_c` / `tds_ppm` / `turbidity_ntu` / `battery_pct` / `distance_cm`）均为可选：

- `bottle-base-c3` 通常上报水温、TDS、浊度、电量；
- `desk-dock-s3` 通常上报重量/校准误差，也可带距离（超声液位）；
- 后端会存储这些字段并在管理后台设备详情/心跳历史中展示；未知字段仍忽略。

### hello

```json
{
  "v": 1,
  "device_id": "sim-dock-01",
  "model": "desk-dock-s3",
  "fw_version": "1.2.0",
  "chip": "esp32s3",
  "mac": "aa:bb:cc:dd:ee:ff",
  "name": "桌面基座 sim-dock-01",
  "ts": "2026-12-06T10:00:00Z"
}
```

### ota/check

```json
{
  "v": 1,
  "device_id": "sim-dock-01",
  "model": "desk-dock-s3",
  "current_version": "1.2.0",
  "request_id": "boot-1765000000"
}
```

### ota/command（后端→设备）

```json
{
  "v": 1,
  "type": "ota",
  "task_id": "b3d1c2f0-...",
  "attempt": 1,
  "deployment_id": "0f2e...",
  "firmware": {
    "id": "89ab...",
    "model": "desk-dock-s3",
    "version": "1.3.0",
    "size_bytes": 1234567,
    "sha256": "64-hex",
    "url": "http://<PUBLIC_HOST>:8080/api/v1/device/firmware/89ab.../download?token=...",
    "url_expires_at": "2026-12-06T10:31:00Z"
  },
  "issued_at": "2026-12-06T10:01:00Z"
}
```

取消：

```json
{"v":1,"type":"cancel","task_id":"...","attempt":1,"reason":"admin_cancelled"}
```

### ota/progress

`state` ∈ `downloading` / `verifying` / `applying`；`progress` 0–100。

```json
{
  "v": 1,
  "device_id": "sim-dock-01",
  "task_id": "b3d1c2f0-...",
  "attempt": 1,
  "state": "downloading",
  "progress": 42,
  "bytes_downloaded": 524288,
  "bytes_total": 1234567,
  "ts": "2026-12-06T10:02:00Z"
}
```

### ota/result

```json
{
  "v": 1,
  "device_id": "sim-dock-01",
  "task_id": "b3d1c2f0-...",
  "attempt": 1,
  "state": "success",
  "from_version": "1.2.0",
  "to_version": "1.3.0",
  "error_code": null,
  "error_message": null,
  "ts": "2026-12-06T10:03:00Z"
}
```

失败时 `state=failed`，常见 `error_code`：`http_404`、`sha256_mismatch`、`flash_error`、`aborted`、`timeout`、`model_mismatch`、`download_error`。

## 业务数据 topic

### drink

```json
{"v":1,"device_id":"sim-dock-01","event_id":"uuid","kind":"drank|missed|refill|away","amount_ml":120,"away_minutes":0,"ts":"..."}
```

### posture

```json
{"v":1,"device_id":"sim-dock-01","record_id":"uuid","kind":"upright|slouch","score":88,"confidence":0.91,"ts":"..."}
```

`posture_lab` 的 `round_labeled` 由桥转换成该格式；`score` 取该轮有人帧均值。

### water

```json
{"v":1,"device_id":"sim-base-01","measurement_id":"uuid","ppm":138,"water_temp_c":25.1,"turbidity_ntu":0.8,"ts":"..."}
```

### reminder

```json
{"v":1,"device_id":"sim-dock-01","event_id":"uuid","request_id":"...","scene":"drink|posture","action":"spoken|skipped","voice_id":"...","reason":null,"ts":"..."}
```

### command / command/result

后端下发：

```json
{"v":1,"type":"measure_water","request_id":"...","issued_at":"..."}
{"v":1,"type":"posture_check","request_id":"...","issued_at":"..."}
{"v":1,"type":"tare_weight","request_id":"...","issued_at":"..."}
{"v":1,"type":"calibrate_weight","request_id":"...","known_g":200,"issued_at":"..."}
```

设备回报：

```json
{"v":1,"device_id":"sim-dock-01","request_id":"...","type":"measure_water","ok":true,"data":{"ppm":138,"water_temp_c":25.1,"turbidity_ntu":0.8},"ts":"..."}
{"v":1,"device_id":"sim-dock-01","request_id":"...","type":"posture_check","ok":true,"data":{"result":"upright|slouch|none","score":88,"confidence":0.91},"ts":"..."}
{"v":1,"device_id":"sim-dock-01","request_id":"...","type":"tare_weight","ok":true,"data":{"weight_g":0,"offset":414186},"ts":"..."}
{"v":1,"device_id":"sim-dock-01","request_id":"...","type":"calibrate_weight","ok":true,"data":{"weight_g":200,"scale":401.39,"offset":414186},"ts":"..."}
```

- `tare_weight` / `calibrate_weight` 固件 1.0.5 起支持：成功会先补发 heartbeat 再回 `command/result`；失败 `error` 为 `scale_not_ready` / `invalid_known_weight` / `scale_invalid_weight`。

- 设备离线不发命令；App API 返回 409。
- `none` 表示本轮无人，不写坐姿表。
- 结果按 `(device_id, request_id)` 幂等入库。

### reminder/command / settings

```json
{"v":1,"type":"reminder","request_id":"...","scene":"drink","voice_id":"...","text":"...","fallback":"内置提示音","issued_at":"..."}
{"v":1,"type":"settings","settings":{...},"voices":{"drink":"clip_id","posture":"clip_id"},"issued_at":"..."}
```

- `settings` retain，设备重连后补发；`reminder/command` 不 retain。
- 实验台真板路径（`sb-sim bridge --audio-url http://<板子IP>`）：收到提醒后先播报再回执，成功才回 `action=spoken`；HTTP 失败回 `action=skipped`、`reason=audio_unavailable`。默认调 `/play?scene=&volume=` 播内置提示音；加 `--tts` 或 `--audio-clip-dir` 时改由 bridge 起临时 HTTP 服务、调 `/playurl?url=&volume=` 流式播放整句 PCM WAV（16-bit，推荐 16 kHz 单声道）。未配 `--audio-url` 的模拟器仍直接回 `spoken`。

## App 实时 topic

后端向 App 发布 retained，**按账号隔离**：

`smartbottle/v1/app/u/{user_id}/{device_id}/state`

```json
{"v":1,"device_id":"sim-dock-01","ts":"...","today_date":"2026-12-06",
 "device":{...},"drink_events":[...],"posture_records":[...],
 "water_readings":[...],"reminder":{...}}
```

- App 用自己账号的 MQTT 凭证（登录响应 `mqtt` 对象）订阅 `${topic_prefix}/{device_id}/state`，即 `smartbottle/v1/app/u/<本人 user_id>/<device_id>/state`；不订阅设备 topic，也订阅不到别人的前缀。
- 后端只在设备有 owner 时发布；无 owner、解绑、禁用时向该 topic 发零长度 retained 清除旧值。旧共享 topic `smartbottle/v1/app/{device_id}/state` 已停用，后端启动时清空其 retained。
- 发布时机：心跳、业务事件、命令结果、提醒发送/回执、设置/语音变更、设备离线。
- 详细字段见 [app-api.md](app-api.md)；账号与凭证规则见 [accounts.md](accounts.md)。

## 后端状态机

```
pending ──下发──> sent ──进度──> downloading ──> verifying ──> applying ──> success
   ▲                 │                │               │             │
   └── retry ────────┴──── failed / timeout / cancel ─┴─────────────┘
```

- `success/failed/cancelled` 终态；重复、迟到、低 attempt 的 report 忽略。
- 进度单调；`sent` 可直接 `success`。
- 成功后乐观更新设备固件版本；心跳版本是最终事实。
- `applying` 不可取消；其余未终态可取消。
- 重试让同一任务 `attempt+1`、回到 pending。
- 进行中 30min 无活动 → failed（timeout）；pending 不超时。
- 同一设备同时只允许一个 OTA 任务，其余排队。

## 在线判定

- 任意合法设备消息刷新 `last_seen_at`（服务端时间），置在线。
- `status offline`/LWT 置离线；5s 内刚有心跳/status 时忽略 LWT，防重连竞争。
- 90s 无消息由 sweeper 置离线（覆盖 broker 重启后残留的 retained online）。
- 后端启动时先把缓存在线置 false，再由 retained status / 心跳恢复。

## MQTT over WebSocket 入口

公网 1883 被安全组/网络拦截时，设备可走已开放的 8080 网关：

```
ws://<PUBLIC_HOST>:8080/mqtt
```

- 由 nginx 网关反向代理到 Mosquitto 内部 `9001` WebSocket 监听。
- 账号、密码、ACL、client_id 规则与 TCP 1883 完全一致；topic 不变。
- ESP-IDF `esp-mqtt` 可用 WebSocket transport；Demo 为明文 `ws://`，正式化用 `wss://`。
- 设备端只需把 broker 地址从 `mqtt://<host>:1883` 改为 `ws://<host>:8080/mqtt`。

## Mosquitto 鉴权（dynamic-security）

不用静态 `passwd`/`acl` 文件；broker 启用 `mosquitto_dynamic_security`，状态在 `/mosquitto/data/dynamic-security.json`（命名卷）。后端启动时**先**完成 dynsec 初始化（带重试）**再**连接 MQTT，通过 `$CONTROL/dynamic-security/v1` 幂等创建三组角色：

| 角色 | 允许 | topic |
| --- | --- | --- |
| `backend` | send / receive / subscribe | `smartbottle/v1/devices/#`、send `smartbottle/v1/app/#`、subscribe `$SYS/broker/version` |
| `device` | send / receive / subscribe | `smartbottle/v1/devices/%c/#` |
| `app-user` | receive / subscribe | `smartbottle/v1/app/u/%u/#`（**只读**，send 保持默认拒绝） |

- `backend` 账号给后端；`device` 账号共享给所有设备；每个 App 账号一个同名（`user_id`）客户端，登录时创建。
- `%c` 是 client_id（设备必须 `client_id = device_id`），`%u` 是用户名。
- **`%u`/`%c` 只能独占一个 topic 层级**（Mosquitto 官方约束）：`u/%u/#` 生效，`u/#`、`u/+/#`、`u/%u/x%u/#` 都不生效。
- 默认 ACL 为 `publishClientSend=false`、`subscribe=false`、receive=true，所以只需给出允许项。
- `app-user` 的 MQTT 密码由后端 HMAC 派生、不落库；改密/重置/禁用时 epoch+1 并 `setClientPassword`/`disableClient`。
- 已知限制：`device` 仍是共享账号，恶意设备可伪造 client_id 冒充其他设备。Demo 接受；正式化换每设备凭证 / mTLS。
- 详细运维（首启初始化、`$CONTROL` 协议、幂等错误、排障）见 [accounts.md](accounts.md)。

## ESP-IDF 接入要点

- `esp_mqtt_client` 配置 LWT：topic `status`、offline payload、QoS1、retain=1。
- `MQTT_EVENT_CONNECTED` 中先 `esp_mqtt_client_subscribe(".../ota/command")`，再发布 online/hello/check。
- MQTT buffer 建议 ≥ 2048 字节；命令 JSON 可能分片，按 `data_len/total_data_len` 累积后再解析。
- 收到 `ota/command`：校验 model、按 `(task_id, attempt)` 去重；下载签名 URL。
- SHA-256：`esp_https_ota` 不提供逐块哈希回调；需要逐块校验时用 `esp_http_client` + `esp_ota_begin/write/end` + `mbedtls_sha256_update`，校验通过后再 `esp_ota_set_boot_partition`。
- 分区表准备两个 OTA app 槽 + otadata；开启 `CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE`。
- 新固件真正启动并连上 MQTT 后再回报 `success`；避免「写入成功但启动失败」被误判为成功。
- 明文 HTTP 仅 Demo；正式化改 HTTPS（8883/443）并启用安全启动与 Flash 加密。

完整文档见 [firmware-ota.md](firmware-ota.md)。
