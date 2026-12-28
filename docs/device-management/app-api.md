# App API 与实时数据

Flutter App 的真实数据接入面。Base：`/api/v1/app`。

## 鉴权

所有业务接口要求登录后的用户会话：

```http
Authorization: Bearer <opaque-session-token>
```

- token 由 `POST /auth/login`（邮箱验证码，未注册自动建号）签发，落库只存 sha256；有效期默认 30 天，服务端可随时撤销。
- 每个接口都校验 `device_id` 归属：只返回/操作当前账号绑定的设备；别人的设备一律 404「设备不存在或未绑定」。
- 设备数据（喝水/坐姿/水质/提醒/设置/语音）按 `device_id` 存储，但读取时按 `bound_at` 过滤——设备换主后新主人看不到前任历史。
- App 不直连设备 topic；实时数据订阅后端发布的**每用户** topic `smartbottle/v1/app/u/{user_id}/{device_id}/state`（MQTT over WebSocket，凭证随登录返回，dynsec `%u` 只放行本人前缀）。

账号接口见 [accounts.md](accounts.md)。

## 错误

非 2xx 返回 `{"detail":"中文提示"}`；客户端按 `detail` 展示。常见：

| 状态 | 含义 |
| --- | --- |
| 401 | 未登录或登录已过期（token 缺失/撤销/过期/账号禁用） |
| 404 | 设备/语音不存在 |
| 409 | 设备离线、语音数量超限 |
| 422 | 参数校验失败（含验证码无效） |
| 502 | 设备执行命令失败 |
| 429 | 登录失败次数过多 / 验证码请求过频 |
| 503 | app API/MQTT 未启用 |
| 504 | 设备命令超时（默认 12s） |

## 接口

分页不用于 app API；列表直接返回数组。

### 设备

- `GET /devices`：当前账号已绑定的设备列表。
  ```json
  [{"id":"sim-dock-01","name":"桌面基座","model":"desk-dock-s3","online":true,
    "last_seen_at":"2026-12-06T14:00:00Z","weight_g":412,"tds_ppm":138,"battery_pct":86}]
  ```
- 设备对象新增 `camera`：主设备关联的独立摄像头（`camera-v1`）信息，未关联或旧一体板为
  `null`。字段：`id,name,model,online,fw_version,ip_address,last_seen_at`。摄像头设备本身
  不绑定账号，不出现在 `/devices` 列表或认领流程中；绑定/认领摄像头设备返回 409。
  示例：`"camera":{"id":"cam-01","name":"独立摄像头","model":"camera-v1","online":true,"fw_version":"1.0.0","ip_address":"192.168.50.9","last_seen_at":"..."}`
- `GET /devices/{device_id}`：单台设备当前状态（字段同 bootstrap.device，未绑定 404）。
- `POST /devices/{device_id}/claim-code`：设备联网并 `active` 后申请一次性认领码。
  后台发到当前登录账号邮箱，返回 202；TTL 10 分钟，冷却 60 秒、每小时最多 5 次。
  设备不存在/未激活 404，已绑定 409，旧设备（`claim_required=false`）409 提示改用绑定码。
- `POST /devices/bind`：用设备 ID + 认领码（或旧绑定码）绑定到当前账号。

  ```json
  {"device_id":"cam-0001","bind_code":"123456"}
  ```

  返回与 `GET /devices/{id}` 相同的设备对象。错误：404「设备不存在或绑定码错误」
  （未激活/码错误/过期不区分）、409「设备已被其他账号绑定」。重复绑定已属于自己的
  设备是幂等成功。新设备认领码一次性，绑定成功即作废；旧设备绑定码成功后轮换。
- `DELETE /devices/{device_id}`：解绑（204）。删除归属、清掉该账号的 retained
  state；新设备回到 `active` 并清空认领字段，旧设备轮换绑定码。设备业务数据保留给
  下一次绑定（按 `bound_at` 隔离）。

### 启动快照

`GET /bootstrap?device_id=&tz_offset_minutes=480`

返回 App 一次性渲染所需全部数据：

```json
{
  "server_time": "2026-12-06T14:00:00Z",
  "user": {"name": "桌边用户"},
  "device": {
    "id": "sim-dock-01", "name": "桌面基座", "model": "desk-dock-s3",
    "online": true, "weight_g": 412, "calibration_error_g": 1.2,
    "signal": "强", "last_heartbeat_label": "3 秒前", "ssid": "sim-wifi",
    "water_temp_c": 25.1, "tds_ppm": 138, "turbidity_ntu": 0.8,
    "battery_pct": 86, "distance_cm": 30.4, "fw_version": "1.0.0",
    "last_seen_at": "2026-12-06T14:00:00Z", "paired": true,
    "camera": null
  },
  "settings": {
    "design_mode": "vibe", "drink_goal": 8, "drink_reminder_minutes": 60,
    "posture_reminder_rounds": 2, "drink_reminder_enabled": true,
    "posture_reminder_enabled": true,
    "drink_windows": [{"start": 540, "end": 1260}],
    "posture_windows": [{"start": 540, "end": 1260}],
    "dnd_range": null, "water_low": 300, "water_high": 500,
    "muted": false, "volume": 60
  },
  "drink_days": [{"date":"2026-12-06","goal_at_day":8,"events":[
    {"time":"2026-12-06T10:00:00Z","type":"drank","amount_ml":120,"away_minutes":0}
  ]}],
  "posture_today": {"date":"2026-12-06","records":[
    {"time":"2026-12-06T10:01:00Z","result":"upright","score":88,"confidence":0.9}
  ]},
  "water_readings": [{"time":"2026-12-06T10:02:00Z","ppm":138,"grade":"good"}],
  "voices": {
    "clips": {"drink": [{"id":"uuid","name":"毒舌女声","source":"builtin",
      "duration_seconds":8.2,"subtitle":"内置","created_at":"..."}], "posture": []},
    "current_ids": {"drink":"uuid","posture":"uuid"}
  },
  "reminder": {"today_count":2,"last_at_label":"14:02","last_scene_label":"喝水","next_at_label":"15:00"}
}
```

- `settings` 不包含 `onboardingCompleted`：这是 App 每安装实例的本地状态。
- `drink_days` 固定 7 天（含今天）；`posture_today` 只含今天；`water_readings` 最多 20 条。
- 首次 bootstrap 会创建该设备的设置行，提醒调度从这里开始。

### 设置

`PUT /settings`

```json
{"device_id":"sim-dock-01","settings":{ ...同上，snake_case... }}
```

- 校验失败返回 422；成功返回规范化后的 settings。
- 落库后通过 MQTT `.../settings`（retained）下发给设备，并更新 app state。
- `onboardingCompleted` 不在服务端存储。

### 喝水

`GET /drink/days?device_id=&count=7&tz_offset_minutes=480`

返回与 bootstrap `drink_days` 相同的数组。

### 水质

- `GET /water?device_id=&limit=20`：按时间倒序。
- `POST /water/measure`

```json
{"device_id":"sim-dock-01","low":300,"high":500}
```

后端向设备发 `.../command`（`measure_water`），等待 `.../command/result`，返回：

```json
{"time":"2026-12-06T14:00:00Z","ppm":168,"grade":"good"}
```

- 设备离线 409；MQTT 未连接 503；超时 504。
- 结果后台落库并发布 app state；设备心跳带 TDS 时也会按 5 分钟/10 ppm 采样。

### 称重归零 / 砝码校准

- `POST /weight/tare` `{"device_id":"bottle-0001"}`：空杯归零。后端走 MQTT `command` 的 `tare_weight`，固件把当前 HX711 原始值写成 offset（NVS `hx711/offset` 持久化）并立即补发 heartbeat；返回 `{"ok":true,"weight_g":0,"offset":414186}`。
- `POST /weight/calibrate` `{"device_id":"bottle-0001","known_g":200}`：砝码校准（`known_g` 10–5000 g）。后端发 `calibrate_weight`（带 `known_g`），固件按 `(raw - offset) / known_g` 更新 scale（NVS `hx711/scale` 持久化）并补发 heartbeat；返回 `{"ok":true,"weight_g":200,"scale":401.39,"offset":414186}`。
- 设备离线 409；MQTT 未连接 503；设备无响应 504；固件错误映射 502（如 `scale_not_ready`、`scale_invalid_weight`）。
- 固件 1.0.5 起支持；校准/归零后 3 秒重建喝水基线，不产生虚假喝水事件。

### 坐姿

- `GET /posture?device_id=&tz_offset_minutes=480`：今日记录。
- `POST /posture/check` `{"device_id":"sim-dock-01"}`：

```json
{"record":{"time":"...","result":"upright","score":91,"confidence":0.93}}
```

无人时 `{"record":null}`。同样走 MQTT 命令/结果。

- `GET /posture/live?device_id=&debug_camera=false`：实时画面（JPEG，`Cache-Control: no-store`）。
  - 主设备关联了独立摄像头时，从关联摄像头的 `ip_address` 拉取 `/jpg`，响应头
    `X-Camera-Source: camera`；未关联时保持旧逻辑，从主设备自身 IP 拉取，响应头为 `board`。
  - 调试版（仅 `APP_ENV=development` 且 `device_id == DEBUG_CAMERA_DEVICE_ID`）在主设备/摄像头
    取帧失败时可回退电脑相机：`X-Camera-Source: computer`；回退也失败返回 503 `computer_failed`。
  - 取帧失败：503 `camera_unavailable`（摄像头初始化失败）/ `frame_failed` / `device_unreachable`；
    关联摄像头不存在或还没上报 IP：409（中文 detail）。App 应清除断开前的旧画面。

### 提醒

`GET /reminders?device_id=&tz_offset_minutes=480`

```json
{"today_count":2,"last_at_label":"14:02","last_scene_label":"喝水","next_at_label":"15:00"}
```

服务端调度器按五道闸（场景开关/静音/时段/免打扰/每日上限+冷却）向设备发 `.../reminder/command`，设备回 `.../reminder`；`today_count` 按 `request_id` 去重统计 sent/spoken。

### 语音库

- `GET /voices?device_id=`：

```json
{"clips":{"drink":[{"id":"uuid","name":"毒舌女声","source":"builtin",
  "duration_seconds":8.2,"subtitle":"内置","created_at":"..."}],"posture":[]},
 "current_ids":{"drink":"uuid","posture":"uuid"}}
```

- `POST /voices`：

```json
{"device_id":"sim-dock-01","scene":"drink","source":"text",
 "text":"该喝水了","clip_name":"","duration_seconds":6.0}
```

返回新增的 clip；每场景最多 5 条，服务器同时把该条设为当前。

- `POST /voices/select` `{"device_id","scene","clip_id"}`
- `POST /voices/reset` `{"device_id","scene"}`（切回第一条内置）
- `DELETE /voices/{clip_id}?device_id=`（内置语音不可删）

选择/删除后会通过 `.../settings` 把当前语音 ID 下发给设备。

## 实时 app state

后端在心跳、业务事件、命令结果、提醒回执、设置/语音变更后发布 retained：

`smartbottle/v1/app/u/{user_id}/{device_id}/state`

```json
{
  "v": 1, "device_id": "sim-dock-01", "ts": "2026-12-06T14:00:05Z",
  "today_date": "2026-12-06",
  "device": { ...同 bootstrap.device... },
  "drink_events": [ ...今日... ],
  "posture_records": [ ...今日最近 10 条... ],
  "water_readings": [ ...最近 6 条... ],
  "reminder": { ...同 bootstrap.reminder... }
}
```

- App 用 `ts` 丢弃过期消息；早于 bootstrap `server_time` 的 retained 旧状态应忽略。
- 只放“今日”数据与最近读数，完整 7 日历史仍走 REST。
- 订阅凭证：登录返回的 `mqtt` 对象（`url/username/password/topic_prefix`）；dynsec 角色只允许订阅 `smartbottle/v1/app/u/%u/#`，拿别人的 user_id 订阅会被 broker 拒绝。
- 后端只在设备有 owner 时发布；解绑/禁用时向该 topic 发零长度 retained 清除旧值。App 不订阅设备 `smartbottle/v1/devices/*`。
- `mqtt` 为 `null`（dynsec 不可用或 `MQTT_ENABLED=false`）时 App 退回纯 REST 刷新。

## Demo 安全边界

- 已移除共享 `APP_API_TOKEN` 与 MQTT `app` 账号；真实模式必须登录，设备归属与 MQTT topic 都按账号隔离。
- 登出只撤销会话并清本地 `sb.auth.v1/sb.device.v1/sb.settings.v1/sb.voices.v1`，服务端归属不受影响；重登后 App 需重新绑定（归属仍是自己，绑定不需绑定码）。
- App 本地会话存 SharedPreferences 明文，正式化换 secure storage；MQTT 密码为账号级，登出不解绑，改密/重置/禁用才轮换。
- 明文 HTTP 与 `ws://`，正式化换 HTTPS/wss。
