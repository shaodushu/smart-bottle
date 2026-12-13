# 设备 WiFi 配网（BLE）

真板 `camera-stream-s3` 不再依赖烧录时写死的 WiFi：绑定设备时，App 通过
**BLE** 把家庭 WiFi 名称/密码写入板子，板子存进 NVS 后重启并连接。换网络只需
重新配一次，不用重烧固件。

> 早期方案是 SoftAP（手机连设备热点再提交凭据）。App 现已改为 BLE：手机不用
> 切走当前 WiFi，失败也不会把手机留在设备热点上。板上仍保留 SoftAP 作为
> 连不上 WiFi 时的兜底。

## 用户流程

1. App「添加设备」输入设备 ID + 绑定码 → 服务端绑定成功（绑定码立即轮换）。
2. App 进入「连接设备 WiFi」：搜索广播配网服务的设备（名称 `SB-S3-XXXX`）。
3. 选择设备，填写 2.4G WiFi 名称和密码 → 写入。
4. 板子保存到 NVS、通知 `saved`、约 1.2 s 后重启，连接新 WiFi。
5. App 收到 `saved` 后完成引导并刷新首页；也可以「跳过，稍后设置」。

账号绑定与服务端在线状态无关；BLE 这一步只影响设备能否连上家庭网络，失败不回滚
账号绑定。

## BLE GATT 约定

| 用途 | UUID | 属性 |
| --- | --- | --- |
| 配网服务 | `6f2a0001-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | — |
| 数据写入 | `6f2a0002-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | Write / Write Without Response |
| 状态 | `6f2a0003-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | Read / Notify |
| 设备信息 | `6f2a0004-7a3c-4e2b-9c5d-1a2b3c4d5e6f` | Read（JSON） |

广播名 `SB-S3-XXXX`，后四位取自 eFuse MAC；广播包含配网服务 UUID，App 用它过滤
扫描结果。

### 数据格式

App 按行写入 ASCII/UTF-8，BLE 单包可能把一行拆开，板子按 `\n` 重新组行：

```text
SSID:HomeWiFi
PASS:password
```

- `SSID:` 行长 ≤ 32 字节；`PASS:` 行长 ≤ 63 字节，可为空（开放网络）。
- 板子收到 `PASS:` 行后立即保存并重启，不要求额外的 `APPLY`。
- 单行缓冲上限 256 字节，超长返回 `error:line too long`。
- `PING` → 状态 `pong`；`RESET` → 清空 NVS 中的 WiFi 后重启。

### 状态值

| 状态 | 含义 |
| --- | --- |
| `idle` | 空闲 |
| `connected` | App 已连上 |
| `ssid` | 已收到 SSID 行 |
| `saved` | 已写入 NVS，即将重启（App 以此判定成功） |
| `pong` | 收到 `PING` |
| `reset` | 已清空 NVS WiFi |
| `error:*` | 参数或指令错误，例如 `error:ssid empty` |

App 的写包大小取 `MTU - 3`，限制在 20–180 字节；默认 MTU 下 20 字节，不需要先协商
MTU。

## 固件行为

实现见 `tools/hardware_lab/firmware/camera-stream-s3/sketch.ino`：

- 启动时读取 NVS（namespace `wifi`，键 `ssid` / `pass`）。
- **NVS 优先于 `secrets.h`**：重新配网不会被烧录时的旧 SSID 覆盖。
- NVS 为空才用 `secrets.h`（原型板的出厂兜底）；两者都没有则开 SoftAP
  `s3cam-posture` / `posture1234` / `192.168.4.1`，并照常开 BLE 配网。
- STA 连接成功时也保持 BLE 广播，方便已联网的设备随时改 WiFi。
- 保存后 `ESP.restart()`；重启仍连不上会回到 SoftAP + BLE 配网。

串口关键日志：

```text
# wifi creds from nvs ssid=...
# ble provisioning ready name=SB-S3-XXXX
# ble status: saved
# rebooting to apply wifi credentials
```

日志不打印 WiFi 密码。

## 构建与烧录

```bash
cd tools/hardware_lab/firmware/camera-stream-s3
uvx --from platformio pio run -e camera-stream-s3
# 烧录（板子接 USB 后）
uvx --from platformio pio run -e camera-stream-s3 -t upload
```

`platformio.ini` 新增 `h2zero/NimBLE-Arduino@^2.6.0`（与 platform-espressif32 9.0.0 /
Arduino core 4.x 匹配）。2026-12-13 实测：编译成功，RAM 23.3%、Flash 21.3%。

## App 侧

- `lib/services/ble/provisioning_protocol.dart`：UUID、行格式、分片。
- `lib/services/ble/wifi_provisioner.dart`：扫描、连接、写特征值、等待 `saved`。
- `lib/providers/wifi_provisioning_provider.dart`：扫描/选择/写入状态机。
- `lib/screens/onboarding/wifi_setup_screen.dart`：配网页面。
- `flutter_blue_plus 2.3.17`（个人/非营利用途，连接时传 `License.nonprofit`）。

平台声明：

- iOS：`NSBluetoothAlwaysUsageDescription`；首次扫描由系统弹权限。
- Android：`BLUETOOTH_SCAN`（`neverForLocation`）、`BLUETOOTH_CONNECT`，Android 11
  及以下回落到 `BLUETOOTH` / `BLUETOOTH_ADMIN` / `ACCESS_FINE_LOCATION`。

## 验证状态

| 项 | 结果 |
| --- | --- |
| 固件编译（含 NimBLE） | 通过（2026-12-13） |
| 固件烧录与启动 | 通过：串口 `# ble provisioning ready name=SB-S3-EE68`，WiFi（`secrets.h`）与摄像头、HTTP 均正常 |
| `flutter analyze` | 无问题 |
| `flutter test` | 62 项通过（含协议分片、配网状态机、配网页错误态） |
| App 真机/iOS 构建 | 插件集成后 `flutter run` 在 iPhone 18 Pro 模拟器启动成功 |
| 手机 BLE 扫描 → 写入 → 设备重启 | 待真机实测（本机终端无蓝牙权限，iOS 模拟器无 BLE 外设） |

## 已知边界

- 广播常开，BLE 层没有配对/加密：附近的人也能连上并写入 WiFi。Demo 阶段可接受；
  正式化建议加“按键进入配网 N 分钟”窗口、绑定码校验或 BLE passkey。
- `RESET` 只清 NVS；如果固件仍带 `secrets.h`，重启后会回落到烧录 SSID。
- 设备只支持 2.4G；5G SSID 会连不上并回到配网模式。
- 扫描/连接依赖系统蓝牙权限；iOS 模拟器通常没有真实 BLE 设备，需要真机验收。
