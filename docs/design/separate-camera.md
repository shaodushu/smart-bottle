# 分离式摄像头接入设计（camera-v1）

> 2026-12-28 · 状态：阶段 1 已实现（单测 / 编译 / 本机假摄像头联调通过；真机待验）
>
> 背景：主控板与摄像头分离，主控板不再接摄像头；摄像头板独立供电、独立联网、独立升级。
> 本文约定阶段 1 的硬件型号、设备身份、关联方式、接口与验收口径。

## 1. 硬件型号

| 型号值 | 对应硬件 | 说明 |
| --- | --- | --- |
| `smart-bottle-s3` | 旧款带摄像头一体板（V1） | 沿用现有型号，不改已有设备/固件，避免 OTA 断档 |
| `bottle-v2` | 新款无摄像头主控板 | 型号与展示先接入；主控固件待新板引脚确认后再烧录 |
| `camera-v1` | 独立摄像头板（ESP32-S3-N16R8 CAM + OV3660/OV2640） | 阶段 1 新增固件与接入流程 |

- `bottle-v2` 不重命名旧型号；旧板继续上报 `smart-bottle-s3`。
- 一个 OTA `model` 对应一个固件目标。`camera-v1` 的固件不得刷到主控板，反之亦然。
- 主控板 `device.model` 受旧 CHECK 约束，新硬件型号统一写 `device.hardware_model`；
  OTA/筛选/App 展示以 `hardware_model or model` 为准。

## 2. 设备身份与关联

- 摄像头是独立 `Device`：有自己的 `device_id`、MQTT 一机一密、激活 token、
  MAC、IP、固件版本与 OTA 记录（`hardware_model = "camera-v1"`）。
- 摄像头不绑定 App 账号，不出现在用户设备列表；直接对它调用绑定/认领接口返回 409。
- 主设备（水杯）新增 `camera_device_id`，由管理端设备详情页关联/解绑：
  - 目标必须是 `hardware_model = camera-v1` 的设备；
  - 不能关联自己；一台摄像头只能关联一台主设备；
  - 解绑只需把 `camera_device_id` 置空，不删除摄像头设备。
- 用户继续只绑定水杯主设备；摄像头权限随主设备归属走，不新增用户绑定流程。
- 摄像头通过 MQTT `hello` / `heartbeat` / `status` 上报 IP、MAC、固件版本，
  后端沿用现有设备状态逻辑落库；无需新的上报接口。
- 阶段 1 的关联由管理端人工选择（先烧录摄像头、联网上线、再在主设备详情关联）。
  首次烧录按 MAC 自动匹配角色/固件、局域网自动发现与绑定在后续阶段实现。

## 3. 实时画面

`GET /api/v1/app/posture/live?device_id=<水杯设备ID>`：

1. 如果主设备配置了 `camera_device_id`，读取关联摄像头的 `ip_address`，请求
   `http://<摄像头IP>/jpg`；
2. 未配置关联摄像头时，保持旧行为，使用主设备自己的 `ip_address`（一体板）；
3. 关联摄像头不存在时返回 409；摄像头尚未上报 IP 时返回 409；
4. 摄像头不可达/取帧失败/摄像头初始化失败沿用现有 503 错误码：
   `device_unreachable` / `frame_failed` / `camera_unavailable`；
5. 响应头 `X-Camera-Source`：关联摄像头取帧为 `camera`，主设备自身取帧为 `board`；
   调试回退仍为 `computer` / `computer_failed`。

App 的局域网直连仍可用：独立摄像头在 `/status` 中返回 `model=camera-v1` 与
`device_id`，App 用关联信息里的摄像头设备 ID 精确匹配；找不到时回退后端接口。

## 4. 摄像头固件（阶段 1）

工程：`tools/hardware_lab/firmware/camera-v1/`（从 smart-bottle-s3 的相机/WiFi/BLE/MQTT
代码精简派生，去掉称重、水质、语音）。

- 端点（80 口）：`GET /`、`GET /jpg`、`GET /stream`、`GET /status`；
- `/status` 至少包含：`model`、`fw_version`、`device_id`、`chip`、`wifi`、`rssi`、
  `psram`、`camera_ready`、`frames`、`fps`；
- NVS 读取 `wifi/ssid|pass`、`prov/device_id|mqtt_uri|mqtt_user|mqtt_pass|api_base|activation`；
- 联网后调用 `/api/v1/device/activate`（`model=camera-v1`），建立 MQTT 连接并发布
  `hello` / retained `status` / 30s `heartbeat`（含 IP、SSID、RSSI、MAC、固件版本）；
- 摄像头初始化失败不阻断联网，`/jpg`、`/stream` 返回 503 `camera_unavailable`；
- BLE 配网沿用现有 GATT UUID，广播名 `SB-CAM-XXXX`（App 端暂不接摄像头配网流程）；
- 固件默认相机引脚沿用旧板的 ESP32-S3-EYE 映射；新摄像头板到货后按实际排线/引脚核对，
  必要时只改 `camera-v1` 的引脚常量。

## 5. 管理端

- 型号常量与 `modelLabel` 增加 `bottle-v2`（新款主控）、`camera-v1`（独立摄像头）；
- 固件上传可选 `bottle-v2` / `camera-v1`；已有 OTA 按 `model` 匹配逻辑直接复用；
- 设备接入页型号选项增加 `camera-v1`，烧录清单为 `tools/provision/manifests/camera-v1.json`；
- 设备详情页新增「摄像头」卡片：展示已关联摄像头（名称、在线、固件、IP），
  可选择一个未关联的 `camera-v1` 设备并保存，或解除关联。
- App 设备详情增加型号、固件与摄像头状态；实时画面文案区分「板载摄像头」与
  「独立摄像头」，不再把独立摄像头显示为板载。
- 探测 `/status` 接受 `model=camera-v1`；关联了摄像头时局域网扫描按摄像头设备 ID 匹配。

## 6. 阶段 1 明确不做

- `bottle-v2` 主控固件与 `posture_check` 远程取帧（主控仍按自身相机处理；新主控板
  先用现有 1.0.9 固件验证无相机启动，待引脚确认后再出新固件）；
- 真实固件 OTA 落盘（所有固件都尚未实现；阶段 1 只保证后端按型号下发不串型号）；
- 首次烧录按 MAC 自动选固件/登记角色（`tools/provision` 仍需后续开发）；
- App 新增摄像头 BLE 配网入口、多摄像头、跨网段发现；
- 摄像头与主控的自动绑定（阶段 1 由管理端人工关联）。

## 7. 验收

- 后端：`pytest` 全通过；新增型号上报、摄像头关联校验、绑定/认领拒绝、实时画面
  使用关联摄像头 IP、无 IP/不存在/不可达、`X-Camera-Source` 的测试；
- 管理端：`tsc --noEmit`、`eslint` 通过；上传固件型号列表、设备接入型号列表、
  设备详情关联/解绑摄像头可用；
- 摄像头固件：`pio run -e camera-v1` 编译通过，产物为 ESP32-S3 应用镜像；
- App：`flutter test` 全通过；`/status` 识别 `camera-v1`、按摄像头 ID 匹配、
  设备解析 camera 字段、实时画面错误码/来源文案有测试；
- 真机联调（硬件到货后）：摄像头板烧录 → 联网上报 IP → 管理端关联 → App 实时画面
  与局域网直连均可用；旧一体板不回退。
