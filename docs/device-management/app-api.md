# App API 与实时数据

Flutter App 的真实数据接入面。Base：`/api/v1/app`。

## 鉴权

所有接口要求：

```http
Authorization: Bearer <APP_API_TOKEN>
```

- `APP_API_TOKEN` 是 Demo 共享 token，配置在 `deploy/.env`；未配置时 app API 返回 503。
- 无账号/登录/多用户；设置与语音库按 `device_id` 作用域存储。
- App 不直连设备 topic；实时数据订阅后端发布的 `smartbottle/v1/app/{device_id}/state`（MQTT over WebSocket，账号 `app`，只读）。

## 错误

非 2xx 返回 `{"detail":"中文提示"}`；客户端按 `detail` 展示。常见：

| 状态 | 含义 |
| --- | --- |
| 401 | token 缺失/错误 |
| 404 | 设备/语音不存在 |
| 409 | 设备离线、语音数量超限 |
| 422 | 参数校验失败 |
| 502 | 设备执行命令失败 |
| 503 | app API/MQTT 未启用 |
| 504 | 设备命令超时（默认 12s） |

## 接口

分页不用于 app API；列表直接返回数组。

### 设备

- `GET /devices`：设备选择列表。
  ```json
  [{"id":"sim-dock-01","name":"桌面基座","model":"desk-dock-s3","online":true,
    "last_seen_at":"2026-12-06T14:00:00Z","weight_g":412,"tds_ppm":138,"battery_pct":86}]
  ```
- `GET /devices/{device_id}`：单台设备当前状态（字段同 bootstrap.device）。

### 启动快照

`GET /bootstrap?device_id=&tz_offset_minutes=480`

返回 App 一次性渲染所需全部数据：

```json
{
  "server_time": "2026-12-06T14:00:00Z",
  "user": {"name": "王鱼"},
  "device": {
    "id": "sim-dock-01", "name": "桌面基座", "model": "desk-dock-s3",
    "online": true, "weight_g": 412, "calibration_error_g": 1.2,
    "signal": "强", "last_heartbeat_label": "3 秒前", "ssid": "sim-wifi",
    "water_temp_c": 25.1, "tds_ppm": 138, "turbidity_ntu": 0.8,
    "battery_pct": 86, "distance_cm": 30.4, "fw_version": "1.0.0",
    "last_seen_at": "2026-12-06T14:00:00Z", "paired": true
  },
  "settings": {
    "design_mode": "vibe", "drink_goal": 8, "drink_reminder_minutes": 60,
    "posture_reminder_rounds": 2, "drink_reminder_enabled": true,
    "posture_reminder_enabled": true,
    "drink_windows": [{"start": 540, "end": 1260}],
    "posture_windows": [{"start": 540, "end": 1260}],
    "dnd_range": null, "water_low": 300, "water_high": 500,
    "demo_mode": false, "muted": false, "volume": 60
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

### 坐姿

- `GET /posture?device_id=&tz_offset_minutes=480`：今日记录。
- `POST /posture/check` `{"device_id":"sim-dock-01"}`：

```json
{"record":{"time":"...","result":"upright","score":91,"confidence":0.93}}
```

无人时 `{"record":null}`。同样走 MQTT 命令/结果。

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

`smartbottle/v1/app/{device_id}/state`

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
- 订阅账号：`app`，只读 `smartbottle/v1/app/#`。App 不订阅设备 `smartbottle/v1/devices/*`。

## Demo 安全边界

- 共享 `APP_API_TOKEN` 与 MQTT `app` 密码会写进 App 构建参数；仅内网/演示使用。
- 明文 HTTP 与 `ws://`，正式化换 HTTPS/wss、每用户或每设备凭证。
