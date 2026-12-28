# 管理端 API

Base：`/api/v1/admin`。除登录外，所有接口要求 `sb_admin_session` HttpOnly Cookie；除登录外的写操作还要求 `X-CSRF-Token` 与合法 `Origin`。

分页：`page` 从 1 开始，`page_size` 默认 20、最大 100；响应 `{items,total,page,page_size}`。错误 `{detail, code?}`，`detail` 为中文提示。

## 认证

管理员使用**邮箱验证码**登录（与 App 同一套 `email_codes` 表，`purpose=admin_login`）：先请求验证码，再用邮箱 + 验证码换取会话。只有 `admin_users.email` 匹配且启用的管理员会真正收到邮件；未知邮箱同样返回 200，不泄露管理员邮箱。

### POST /auth/email-code

```json
{"email":"admin@example.com"}
```

返回 `{"expires_in_seconds":600}`；非法邮箱 422；同邮箱 60 秒冷却、每小时 5 次，超出 429；`Origin` 必须命中 `ADMIN_ORIGINS`（403）。
验证码 6 位数字，默认 10 分钟有效，最多尝试 5 次，成功后作废。配置了 `SMTP_HOST` 时发邮件（主题 `【喝一杯水】管理员登录验证码`，见 [`../design/email-template.md`](../design/email-template.md)）；未配置或发送失败时只写后端 WARNING 日志。

### POST /auth/login

```json
{"email":"admin@example.com","code":"145896"}
```

200 返回：

```json
{"user":{"id":1,"username":"admin","email":"admin@example.com","display_name":"管理员"},"csrf_token":"...","expires_at":"2026-12-06T14:00:00Z"}
```

同时 `Set-Cookie: sb_admin_session=...; HttpOnly; SameSite=Lax; Path=/`。
验证码不匹配/过期/已用/次数用尽，或邮箱不是启用的管理员 → 401「验证码无效或已过期」；连续 5 次失败锁定 15 分钟，返回 429。
`admin_users.email` 由 `ADMIN_EMAIL` 种子/回补（留空回落 `SMTP_FROM`/`SMTP_USERNAME`）；`ADMIN_EMAILS`（逗号分隔）会在启动时幂等补建额外管理员行。容器内可用 `python -m app.cli set-admin-email --email <新邮箱>` 改绑并解锁，或用 `python -m app.cli add-admin --email <邮箱> [--email <邮箱> ...]` 添加/启用管理员并解除锁定。

### POST /auth/logout

需 CSRF；撤销会话、清 Cookie，返回 204。

### GET /auth/me

返回当前用户与 `csrf_token`；登录页刷新后由前端调用以恢复 CSRF token。

## 总览与系统

- `GET /stats`：设备总数/在线/离线、按型号与固件版本分布、固件数量、部署/任务 24h 统计、最近事件。
- `GET /system/status`：`mqtt_connected`、`db_ok`、版本、uptime、服务器时间。
- `GET /device-onboarding`：MQTT 接入 host/port/用户名、topic 模板、模拟器命令，以及 App 接入信息（`app_api_base`、`app_mqtt_ws_url`、`app_auth`、`app_state_topic`、`app_bind_required`）；**不返回密码或 token**。App 实时 topic 是每用户前缀 `smartbottle/v1/app/u/<user_id>/<device_id>/state`，凭证随登录下发。

## 设备

- `GET /devices?q=&online=true|false&model=&fw_version=&page=&page_size=&sort=last_seen_at&order=desc`
  - 设备字段：`id,name,model,hardware_model,camera_device_id,linked_main_device_id,fw_version,online,offline_reason,last_seen_at,last_heartbeat_at,rssi_dbm,uptime_s,free_heap_bytes,ip_address,ssid,weight_g,calibration_error_g,water_temp_c,tds_ppm,turbidity_ntu,battery_pct,distance_cm,chip,mac,notes,status,provisioned_at,activated_at,claim_required,last_seen_seconds_ago,active_task`
  - 硬件型号为 `smart-bottle-s3`（旧带摄像头一体板）、`bottle-v2`（新款无摄像头主控）、`camera-v1`（独立摄像头）；`model` 保留旧约束值，筛选/OTA/展示以 `hardware_model or model` 为准。`linked_main_device_id` 仅摄像头设备有值，表示当前占用它的主设备。
- `GET /devices?status=pending|active|bound|disabled|retired`：按接入状态筛选；`sort` 支持 `status`。
- `GET /devices/{id}`：详情 + `camera`（已关联的 `camera-v1` 设备完整对象，未关联为 `null`）+ 最近 60 条心跳 + 最近 5 个任务 + 最近 20 个事件 + `business`（今日饮水/坐姿/提醒/最近水质）+ `recent_activity`（四类业务事件合并，最多 20 条）+ `owner`（`id/email/display_name/bound_at`，未绑定为 `null`）+ 旧设备 `bind_code`/`bind_code_set_at`。新设备 `bind_code=null`，不展示认领码明文。
- `PATCH /devices/{id}`：`{"name":"...","notes":"...","camera_device_id":"cam-01"}`；`camera_device_id` 可设为 `camera-v1` 设备 ID 或 `null` 解除关联。校验：目标必须是 `camera-v1`、不能是设备自身、不能被其他主设备占用（409）；摄像头设备本身不能关联摄像头（422）。审计 `device_update`。
- `POST /devices/{id}/bind-code`：旧设备轮换绑定码，返回 `{"bind_code","created_at"}`；审计 `device_bind_code_rotated`。新设备不应调用（App 用邮件认领码）。
- `POST /devices/{id}/claim-code/resend`：`{"email":"user@example.com"}`；仅 `claim_required=true` 且未绑定的 `active` 设备；受 60 秒冷却/每小时 5 次限制；审计 `device_claim_code_resent`，不返回明文。
- `POST /devices/{id}/revoke`：置 `disabled` 并 dynsec `disableClient`；审计 `device_revoked`。
- `POST /provisioning/tasks`：`{device_id,model,name?,wifi_ssid?,wifi_pass?,firmware_version?,rework?}`；`model` 支持 `smart-bottle-s3`、`desk-dock-s3`、`bottle-base-c3`、`camera-v1`；预建一机一密并返回 `{task_id,device_id,model,status}`；审计 `provisioning_task_created`。
- `GET /provisioning/tasks/{task_id}`：任务状态、固件 SHA、工位、错误。
- `GET /devices/{id}/heartbeats?limit=60`
- `GET /devices/{id}/tasks?page=&page_size=`

## App 用户

前缀 `/api/v1/admin/users`；全部要求管理员 Cookie，写操作要求 CSRF。字段与规则见 [accounts.md](accounts.md)。

- `GET ""?q=&page=&page_size=`：分页列表，`q` 搜邮箱/昵称；每项含 `is_active`、`last_login_at`、`device_count`、`devices:[{id,name,online}]`。
- `GET /{user_id}`：详情 + `bindings:[{device_id,name,online,bound_at}]` + `active_sessions`。
- `POST /{user_id}/disable`：禁用账号；撤销全部会话、`mqtt_epoch+1`、dynsec `disableClient`。
- `POST /{user_id}/enable`：启用；`mqtt_epoch+1`、dynsec 新密码 + `enableClient`。
- `POST /{user_id}/sessions/revoke`：撤销全部会话（MQTT 凭证不受影响）。
- `POST /{user_id}/devices/{device_id}/unbind`：强制解绑；轮换绑定码并清除该用户 retained state。

## 固件

- `GET /firmwares?model=&q=&include_deleted=&page=&page_size=`
- `POST /firmwares`（multipart）：`file`（`.bin`）、`model`、`version`（`X.Y.Z`）、`notes?`
  - `model` 支持 `smart-bottle-s3`、`desk-dock-s3`、`bottle-base-c3`、`bottle-v2`、`camera-v1`；部署按 `hardware_model or model` 精确匹配，不会把摄像头固件下发到主控板。
  - 流式落盘 + SHA-256；校验 ESP magic `0xE9`；`(model,version)`、`(model,sha256)` 唯一；超 16 MiB 返回 413。
- `GET /firmwares/{id}`；`GET /firmwares/{id}/download`（管理员 Cookie）。
- `DELETE /firmwares/{id}`：软删；被部署引用时 409。

## 升级部署

创建：

```json
{
  "name": "基座 v1.3.0 灰度",
  "firmware_id": "uuid",
  "target_type": "all",
  "device_ids": null,
  "online_only": false,
  "exclude_current_version": true
}
```

- `target_type=all`：该固件型号下所有设备；`devices`：显式 ID，型号必须匹配。
- `online_only=false` 默认包含离线设备（任务 pending，上线补发）。
- `exclude_current_version=true` 跳过已是目标版本的设备。
- 目标在创建时快照；零目标返回 409；正在升级的设备跳过并在响应 `skipped` 中返回。
- 返回 201 `{deployment, skipped}`。

其它：

- `GET /deployments?status=&firmware_id=&q=&page=&page_size=`
- `GET /deployments/{id}`：汇总 + 最近 50 个任务。
- `GET /deployments/{id}/tasks?status=&device_id=&page=&page_size=`
- `POST /deployments/{id}/retry`：`{"device_ids": ["..."]}` 可选；failed/cancelled → pending，attempt+1。
- `POST /deployments/{id}/tasks/{task_id}/retry`
- `POST /deployments/{id}/cancel`：取消 pending/sent/downloading/verifying；applying 返回 409 列表。

## 事件与审计

- `GET /events?type=&device_id=&page=&page_size=`：上线/离线/注册/固件变化/OTA。
- `GET /audit-logs?action=&actor=&page=&page_size=`：管理员登录、设备改名、绑定码轮换、固件上传/删除、部署创建/重试/取消、App 用户禁用/启用/撤会话/解绑。

## 设备侧下载

```
GET /api/v1/device/firmware/{firmware_id}/download?token=<itsdangerous token>
```

无需 Cookie/Header；token 30 分钟有效，绑定 firmware + task + device；返回 `application/octet-stream`、`Content-Length`、`ETag`、`X-Firmware-SHA256`、`Cache-Control: no-store`；不支持 Range。
