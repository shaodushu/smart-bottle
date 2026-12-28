# 固件与 OTA 流程

## 上传

`POST /api/v1/admin/firmwares`（管理员 Cookie + CSRF）：

- `file`：只能 `.bin`；ESP 应用镜像 magic `0xE9`（由 `REQUIRE_ESP_MAGIC` 控制）。
- `model`：`desk-dock-s3` / `bottle-base-c3` / `smart-bottle-s3` / `bottle-v2` / `camera-v1`。
- `version`：`X.Y.Z`，允许前导 `v`。
- `notes`：更新说明。

后端边读边写 `.tmp/<uuid>.part` 并计算 SHA-256；超过 `MAX_FIRMWARE_BYTES`（16 MiB）立即 413；校验通过后原子移动到 `FIRMWARE_DIR/<model>/<firmware_id>.bin`。
同一 `(model,version)` 或 `(model,sha256)` 重复返回 409。已被部署引用的固件禁止删除。

## 下发

创建部署时给目标设备建 `upgrade_task`（pending）。`OtaDispatcher` 只给在线设备发 `ota/command`：

- 指令不 retain；QoS 1；离线设备任务保留，上线/心跳/`ota/check` 后补发；
- 同一设备只跑一个 OTA；其余 pending 排队；
- `sent` 每 120s 重发（同 `task_id + attempt`）；30min 无活动置 failed/timeout。

指令中的 `firmware.url` 是短时签名 URL：

```
{PUBLIC_BASE_URL}/api/v1/device/firmware/{firmware_id}/download?token=<token>
```

`itsdangerous` 签名内容包含 `firmware_id/model/version/sha256/task_id/device_id`，默认 30 分钟过期。下载接口校验签名、过期、任务与设备归属、部署未取消，流式返回文件，不要求 Header/Cookie。

## 设备端执行（ESP-IDF）

1. 校验 `firmware.model` 与自身型号一致；按 `(task_id, attempt)` 去重（NVS 持久化）。
2. `esp_http_client` 流式下载 URL，边下边 `mbedtls_sha256_update`；每 5s 或 10% 发 `ota/progress`。
3. SHA-256 与指令不一致 → `ota/result failed, error_code=sha256_mismatch`，不切分区。
4. 使用 `esp_ota_begin` / `esp_ota_write` / `esp_ota_end` 写 OTA 分区；校验通过后 `esp_ota_set_boot_partition`，重启。
5. 新固件启动并连上 MQTT 后再回报 `success`；若开启回滚，在稳定运行后调用 `esp_ota_mark_app_valid_cancel_rollback()`。
6. 失败回报 `failed`，带 `error_code/error_message`；管理后台可重试。

注意：`esp_https_ota` 不提供逐块 SHA-256 回调；需要严格 SHA-256 校验时使用 `esp_http_client` + `esp_ota_write` 手工路径。若使用 `esp_https_ota`，可依赖镜像签名/安全启动保证真实性，并理解与 SHA-256 校验的差异。

## 分区与发布

- 分区表需两个 OTA app 槽 + `otadata`；镜像大小不能超过 OTA 槽。
- 建议开启 bootloader rollback；首启失败可回滚到旧分区。
- 版本号写入 `esp_app_desc_t.version`，`hello/heartbeat/status` 上报 `esp_app_get_description()->version`。
- Demo 允许明文 HTTP；正式化改 HTTPS，MQTT 走 TLS。

## 管理后台操作

1. 固件页上传 `.bin`，确认 SHA-256 与本地 `shasum -a 256` 一致。
2. 新建升级：选择固件 → 全部该型号或手选设备 → 可选仅在线/跳过当前版本 → 确认下发。
3. 部署详情看每台设备的状态与进度；失败可单任务重试或批量重试；进行中可取消（applying 除外）。
4. 设备详情看固件版本、心跳、事件与升级历史。

## 已知限制

- 只支持 `.bin` ESP 应用镜像；不支持合并镜像、差分升级、断点续传。
- 下载 URL 不支持 Range。
- 固件只做完整性校验，不做来源签名；正式化需安全启动/签名清单。
- 截至 2026-12-28，真机固件 `smart-bottle-s3` 1.0.8/1.0.9 与 `camera-v1` 1.0.0 的
  `ota/command` 尚未落盘实现（只记录日志），真实 OTA 仍待开发；当前只有 `sb-sim`
  模拟器能跑通升级流程。`camera-v1` 首次上线需通过 USB 整片烧录。
