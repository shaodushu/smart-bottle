# 智能水杯版本说明 · App 0.5.2+6 / camera-v1 1.0.0（阶段 1）

> 2026-12-28。分离式摄像头方案的第一阶段：先把「独立摄像头板」作为独立设备接入、能被管理端
> 关联、能被 App/后端取到实时画面。`bottle-v2` 主控固件与真实 OTA 不在本阶段。
> 约定与验收清单见 [`design/separate-camera.md`](design/separate-camera.md)。

## 本阶段完成

### 硬件型号与设备关联

- 新增型号：`bottle-v2`（新款无摄像头主控）、`camera-v1`（独立摄像头）；旧一体板继续用
  `smart-bottle-s3`。型号写入 `Device.hardware_model`，OTA/筛选/展示以 `hardware_model or model` 为准。
- `camera-v1` 是独立 `Device`：自己的 `device_id`、MQTT 一机一密、激活 token、IP、固件版本。
  它不绑定 App 账号，直接绑定/认领会返回 409；也不会出现在用户设备列表。
- 主设备新增 `camera_device_id`，由管理端设备详情的「摄像头」卡片关联/解绑：
  只能关联 `camera-v1`、不能关联自己、一台摄像头只能被一台主设备占用；`DeviceOut` 增加
  `camera_device_id` / `linked_main_device_id`，详情增加 `camera`。
- 固件上传允许 `bottle-v2` / `camera-v1`；部署按型号精确匹配，避免把摄像头固件下发到主控板。
  设备接入白名单增加 `camera-v1`（`bottle-v2` 待主控固件就绪后再开放）。

### 实时画面

- `/api/v1/app/posture/live`：主设备关联摄像头时，从关联摄像头的 `ip_address` 拉 `/jpg`，
  响应头 `X-Camera-Source: camera`；未关联时保持旧行为（主设备自身 IP，`board`）。
- 关联摄像头不存在、未上报 IP 返回 409（中文 detail）；摄像头不可达/取帧失败/初始化失败仍为
  503 `device_unreachable` / `frame_failed` / `camera_unavailable`；调试版电脑相机回退逻辑保留。
- App 实时画面不再把独立摄像头显示为「板载」：来源 `camera` 或本地关联摄像头时显示
  「独立摄像头已启动」，错误文案按独立/板载区分，并直接展示后端 409 中文说明。
- App 局域网直连接受 `/status` 的 `model=camera-v1`；关联独立摄像头时按 `camera.id` 精确匹配，
  非精确回退只接受 `camera-v1`，不把旧一体板当独立摄像头；`bottle-v2` 不会被当作摄像头。
- App 设备对象新增 `model`、`fw_version`、`camera`（启动快照与实时 state 都会下发），
  设备页/设置展示型号、固件与关联摄像头（名称、在线、固件、IP）；本地设备缓存兼容旧格式并会
  保存/清除摄像头关联。

### 摄像头固件

- 新增 `tools/hardware_lab/firmware/camera-v1/`（`MODEL=camera-v1`、`FW_VERSION=1.0.0`），
  从 `smart-bottle-s3` 1.0.9 精简：保留相机、WiFi、BLE 配网、激活回调、MQTT
  `hello/status/heartbeat/LWT`；去掉称重、水质、音频、提醒、坐姿命令。
- 端点：`/`、`/jpg`、`/stream`、`/status`（含 `model/fw_version/device_id/chip/wifi/rssi/psram/
  camera_ready/sensor/frames/fps/uptime_s/mac`）。相机初始化失败不阻断联网，`/jpg`、`/stream`
  返回 503 `camera_unavailable`；运行时取帧失败返回 503 `frame_failed`。
- BLE 名 `SB-CAM-XXXX`（GATT UUID 不变）；仅未联网时广播。阶段 1 App 未接摄像头 BLE 配网，
  需在设备接入任务中预写 WiFi，或后续补配网入口。
- 烧录清单 `tools/provision/manifests/camera-v1.json`（16 MB、`default_16MB.csv`、NVS 0x9000/0x5000）。
- 编译：`pio run -e camera-v1` 成功（RAM 20.9%、Flash 22.5%）；`firmware.bin` 1,488,496 B，
  SHA-256 `1AD0E6B8F64C4465C55EBD620F1208B5E8DBADF906C58ECE443A893BC3391D20`；esptool image-info
  校验通过。**未烧录**。

## 验证

- 后端 `pytest`：**94 passed**（新增型号上报/OTA 按型号、设备接入 `camera-v1` 身份与激活、
  摄像头关联校验、禁止绑定/认领、bootstrap 下发摄像头、实时画面来源与错误分支）。
- Flutter `flutter test`：**107 passed**；`flutter analyze`（ASCII 路径）`lib/` 与 `test/` 无新增问题。
- 管理端 `tsc --noEmit`、`eslint .` 均通过；无头 Chrome 实测登录 → 设备详情「摄像头」卡片 →
  切换关联 A/B 并恢复，后端 200 且 `linked_main_device_id` 联动正确。
- 本机联调：用假 camera HTTP 服务（192.168.1.177:80，真实 `/jpg`）把 `cam-admin-ui-a` 置为在线，
  App bootstrap 返回关联摄像头；`/app/posture/live?device_id=cam-0001` 返回 200、45,843 字节 JPEG，
  `X-Camera-Source: camera`，取到的内容与源图逐字节一致。测试后已恢复该摄像头原状态。

## 硬件与联调待办

- 摄像头板到货后按实物核对 `camera-v1` 排线/引脚、PWDN/RESET、PSRAM（`qio_opi`）、OV3660/OV2640 探测、
  画面方向与 XCLK；必要时只改 `camera-v1` 的 `PIN_*` / `CAMERA_VFLIP` / `CAMERA_XCLK_HZ`。
- 摄像头需在设备接入任务中预写 WiFi；烧录后检查 `/status`、`/jpg` 与 MQTT `hello/heartbeat`。
- 本机 `tools/provision` 的 `bash build.sh` 与 manifest 中 `~/.platformio/.../boot_app0.bin`
  在 Windows 下需要先适配（旧 `smart-bottle-s3` 清单同样存在）；当前固件已用 PlatformIO 在
  本机编译通过，真机烧录前需确认整片烧录路径。
- 阶段 2：`bottle-v2` 主控固件（无相机、远程抓拍/局域网取帧）、真实固件 OTA、首次烧录按
  MAC/角色自动选固件、自动发现与自动关联、App 摄像头 BLE 配网。
