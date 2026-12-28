# 喝一杯水 · 桌面健康助手

> 以水杯为入口的桌面健康助手：自动记录喝水、坐姿抽查、水质筛查，并用一句有性格的话提醒你。
> 本仓库是 **Flutter App**，由 Obsidian 项目「智能饮水瓶 / 桌面健康助手」的 PRD、HTML 原型与硬件材料实现而来。

当前版本是 **真实设备数据版**：
- P0 设备绑定 + P1–P8 八个业务页
- 空态、离线、测量中/超时、绑定失败等真实状态
- 科幻手账风视觉：暖白纸底 + 细墨线单描边轻阴影 + 霞鹜文楷 + WorkBuddy 生图的手绘图标/吉祥物/插画，叠加靛蓝/青色精密笔触（方格纸、HUD 角标、扫描线、示波器折线、刻度环）——手绘 × 科技融合（规范见 [`docs/design/ui-guidelines.md`](docs/design/ui-guidelines.md)）
- 所有数据来自 `/api/v1/app` 与真实设备：设备/水质/喝水/坐姿/提醒/设置/语音，并通过 MQTT over WebSocket 订阅后端 app state 实时刷新

## 截图

| 首页 | 喝水记录 |
| --- | --- |
| ![首页](docs/screenshots/02-home-vibe.png) | ![喝水记录](docs/screenshots/03-drink.png) |

| 水质 | 提醒与语音 |
| --- | --- |
| ![水质](docs/screenshots/06-water.png) | ![提醒与语音](docs/screenshots/05-remind.png) |

| 新建语音 | 设备 |
| --- | --- |
| ![新建语音](docs/screenshots/07-voice.png) | ![设备](docs/screenshots/08-device.png) |

更多截图（添加设备、坐姿、我的、登录）在 [`docs/screenshots/`](docs/screenshots/)。截图均为 2026-12-18 使用真实账号、真实设备在 iPhone 18 Pro 模拟器上的实际画面（V3 科幻手账），没有演示数据。手绘插画/图标的生成与后处理流程见 [`tools/art_gen/README.md`](tools/art_gen/README.md)。

## 快速开始

环境：Flutter 3.44.2 / Dart 3.12.2；iOS 验证使用 Xcode 27.2 的 iOS 26.5/27.0 模拟器。

```bash
cd /Users/baymax/Code/smart-bottle
/Users/baymax/flutter/flutter/bin/flutter pub get
```

启动 iOS 模拟器（`flutter emulators` 列不出 iOS 模拟器，直接用 UDID）：

```bash
xcrun simctl boot 5D6064EB-2EEC-4576-8F88-1B4E37CBD38A || true
xcrun simctl bootstatus 5D6064EB-2EEC-4576-8F88-1B4E37CBD38A -b
/Users/baymax/flutter/flutter/bin/flutter run -d 5D6064EB-2EEC-4576-8F88-1B4E37CBD38A
```

首次启动先进入首页（未登录也可浏览各 Tab 与空态）；点右上角 `+` 添加设备、进入个人资料或修改账号设置时再引导邮箱验证码登录，登录后需要时再进入绑定页，输入**设备 ID + 绑定码**完成绑定。绑定码在管理端设备详情查看/轮换。

本机后端地址默认是 `http://127.0.0.1:8080`；连接其他服务时传 `--dart-define=API_HOST=<host> --dart-define=API_PORT=<port>`。开发便利可用 `API_DEVICE_ID` / `API_BIND_CODE` 自动绑定指定设备（两者都是明文开发参数，不要用于生产分发）。

静态检查与测试：

```bash
flutter analyze
flutter test
```

### iOS 模拟器构建说明

`flutter build ios --simulator` 在当前工具链（Flutter 3.44.2 + Xcode 27）会因 `lipo -verify_arch` 只接受单架构而失败；这是 Flutter 工具与 Xcode 27 的兼容问题，不是 App 代码问题。当前用 `flutter run -d <UDID>` 在模拟器上验证。
项目已在 `ios/Flutter/Debug.xcconfig` / `Release.xcconfig` 里加 `EXCLUDED_ARCHS[sdk=iphonesimulator*]=x86_64`。需要命令行构建产物时，用 `xcodebuild` 显式指定 arm64（已实测通过）：

```bash
flutter build ios --config-only --simulator
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
```

Android 平台目录已生成，但本机没有 Android 模拟器，且 `maven.google.com` 不可达，未做 Android 构建验证。

## 页面与交互

| 页面 | 内容 |
| --- | --- |
| P0 添加设备 `/add-device` | 设备 ID + 绑定码、格式校验、绑定中/成功/失败、错误保留可重试 |
| P1 首页 `/home` | 问候、mascot 吐槽、喝水环、坐姿/水质/提醒三行、测一次水质、设备状态脚注、右上角 + 添加设备 |
| P2 喝水记录 `/drink` | 日期回看、7 日柱状、次数/总量、四类事件（喝了/没喝到/加水/离开）、空态 |
| P3 水质 `/water` | 当前读数、分级、趋势、测一次、测量中/超时/无效/离线、历史记录 |
| P4 坐姿 `/posture` | 下次抽查、三格统计、最近 10 条、含胸/坐直、抽查动作 |
| P5 我的 `/settings` | 账号、提醒设置/目标/数据入口（二级页：提醒与语音、喝水目标、水质阈值与本地保留）、设备、关于 |
| P6 语音 `/voice` | 内置/文字两种来源、60 字上限、保存失败保留输入 |
| P7 设备 `/device` | 在线/心跳、重量、音量、静音、空杯归零、砝码校准、重新绑定、解绑 |
| P8 个人资料 `/profile` | 昵称（二级页编辑）、通过邮箱验证码重置密码、退出登录 |

底部 4 Tab：首页 / 喝水 / 坐姿 / 我的。“我的”页只做索引：提醒设置、目标、数据分别进入二级页；个人资料里的昵称编辑和密码重置也各自进入二级页，密码通过邮箱验证码重置，不再要求当前密码。水质从首页水质行进入，设备从首页设备状态或“我的”页进入，语音编辑从“我的 → 提醒设置”进入；添加设备用首页右上角 +。

## 架构

```text
lib/
├── main.dart / app.dart          # 启动、MaterialApp.router、科幻手账风主题
├── config/                       # AppConfig、ApiConfig（服务端地址）
├── router/                       # go_router：4 Tab Shell + push 页面
├── theme/                        # AppTokens（纸墨调色板）、AppType（WenKai/PatrickHand）、间距/圆角/动效令牌
├── models/                       # 设置、时段、账号、设备、喝水、坐姿、水质、语音、提醒
├── services/
│   ├── repositories/             # SmartBottleRepository + API 实现
│   ├── storage/                  # SharedPreferences
├── providers/                    # Riverpod StateNotifier 按域拆分
├── screens/                      # P0–P8 + AppShell
└── widgets/                      # 卡片/按钮/chip/分段/开关/滑杆/环/柱/折线/波形、sketch 手绘与 blueprint 精密原语、AppIcon、MascotView
assets/
├── fonts/                        # LXGW WenKai Lite（Regular/Medium）+ Patrick Hand 及 OFL 许可
├── icons/                        # 47 个手绘单色图标（1x/2x/3x PNG）
├── art/                          # 吉祥物 7 表情 + 登录/引导插画
└── paper/                        # 256×256 可平铺纸纹
tools/art_gen/                    # WorkBuddy ImageGen 提示词清单、批量生图与后处理脚本
```

- 状态管理：`flutter_riverpod 2.6.1`，手写 `StateNotifierProvider`，不生成代码。
- 路由：`go_router 14.8.1`，`StatefulShellRoute.indexedStack` 管 4 Tab；push 页隐藏底栏。
- 主题：`AppTokens extends ThemeExtension` 提供唯一科幻手账风皮肤（纸色/墨色/蜡笔蓝/状态三色/描边 + 靛蓝青 `techInk/techLine/grid/scan`）；字号走 `AppType`（霞鹜文楷 + Patrick Hand 数字），间距/圆角/触控尺寸走 `AppSpace`/`AppRadius`/`AppSize`，动效走 `AppMotion`；描边、胶带、便签、纸纹等手绘原语与方格纸/HUD/扫描线/示波器/刻度环等精密原语在 `lib/widgets/sketch/`（`blueprint.dart`），图标统一走 `AppIcon`。完整规范见 [`docs/design/ui-guidelines.md`](docs/design/ui-guidelines.md)。
- 数据：UI 只依赖 `SmartBottleRepository`；运行时注入 `ApiSmartBottleRepository`（REST + 每用户 MQTT state）。
- 账号：邮箱验证码免密登录，未注册邮箱首次登录自动创建账号并随机分配昵称/头像；`AuthNotifier` 管会话，token 变化时重建 repository、断开/重连实时通道。首页/喝水/坐姿/我的等页面未登录也可浏览，添加/认领设备、个人资料与设置保存等需要账号的操作会引导登录。
- 持久化：`sb.settings.v1`、`sb.voices.v1`、`sb.device.v1`、`sb.auth.v1` 存 SharedPreferences；喝水/坐姿/水质历史从服务端加载。退出登录会清掉与账号绑定的本地数据。

### 连接真实服务

```bash
flutter run \
  --dart-define=API_HOST=<host> --dart-define=API_PORT=<port> \
  --dart-define=MQTT_WS_URL=ws://<host>:<port>/mqtt
```

连接账号服务需要登录：App 启动先进入首页，绑定设备或进入需要账号的入口时再用邮箱验证码换取 Bearer token 和该账号自己的 MQTT 凭证（dynsec），无需在构建参数里放共享 token。开发便利可用 `API_DEVICE_ID` / `API_BIND_CODE` 自动绑定指定设备（两者都是明文开发参数，不要用于生产分发）。

- 真实公网 IP 不写进 `lib/`、README 或提交信息，只存在于 `docs/obsidian/` 的材料原文；联调用 `--dart-define` 传入。
- 真实模式：`GET /api/v1/app/bootstrap` 取全部初始数据；喝水/坐姿/水质/提醒/设置/语音走 REST；MQTT 只订阅 `smartbottle/v1/app/u/{user_id}/{device_id}/state`，不订阅设备 topic，也读不到别的账号。
- 设备绑定：添加设备页输入**设备 ID + 绑定码**（绑定码在管理端设备详情查看/轮换），绑定成功后旧码立即失效。
- 语音当前提供内置选择与文字稿保存；录音、上传、音频试听尚未接入，界面不提供示例入口。
- 喝水判定、坐姿判定不在 App 内实现；提醒由服务端调度器按五道闸下发，App 只展示结果和配置，符合 PRD「设备本地判定、云端判定坐姿、App 薄客户端」的分工。

## 设备管理后台

仓库包含与 Flutter App 独立的设备管理后台，App 接入同一套数据：

- 后端 `server/`：FastAPI + SQLite + aiomqtt，管理端 API、设备心跳/在线状态、固件与 OTA 状态机。
- 管理后台 `admin/`：Next.js 16 + Ant Design，登录、总览、设备列表/详情、固件上传、升级部署、事件、审计、设备接入说明。
- 设备链路：Mosquitto MQTT（状态/心跳/OTA 指令/进度/结果），固件走短时签名 URL 下载。
- 设备模拟器 `tools/device_sim/`：没有真实固件时验证完整 OTA 链路。
- 部署 `deploy/compose.yaml`：Mosquitto + 后端 + 管理后台 + 网关（8080 对外，管理页与 API 同源）一键起。

快速开始（占位符 `<PUBLIC_HOST>` 用完即填，不要提交真实 IP/密码）：

```bash
cp deploy/.env.example deploy/.env
# 填 SECRET_KEY / ADMIN_EMAIL / MQTT_PASSWORD / MQTT_DEVICE_PASSWORD
# 以及 MOSQUITTO_DYNSEC_PASSWORD（≥12 字符，首启生成 dynsec 配置）
# 和 PUBLIC_BASE_URL / MQTT_PUBLIC_HOST / ADMIN_ORIGINS；可选 SMTP_* 用于发验证码
docker compose -f deploy/compose.yaml --env-file deploy/.env up -d --build
```

管理后台：`http://<PUBLIC_HOST>:8080`（网关同源代理 `/api`）；健康检查：`http://<PUBLIC_HOST>:8080/healthz`；MQTT：`1883`，若被安全组拦截可走 `ws://<PUBLIC_HOST>:8080/mqtt`。

完整文档：[`docs/device-management/`](docs/device-management/)（架构、MQTT 契约、管理端 API、App API、固件/OTA、安全边界、验收清单）。

## 材料归档

完整 Obsidian 项目在 [`docs/obsidian/`](docs/obsidian/)，索引与敏感信息说明见 [`docs/README.md`](docs/README.md)。包含：

- 主索引、方案与依据、硬件工程与制造、面包板验证、UI 原型说明、飞书核对、待评审清单
- PRD / 市场调研 / 硬件清单 docx、项目跟踪 xlsx
- 可行性报告、可操作 HTML 原型、静态 UI 原型
- 方案报告 HTML/PDF、12+ 张 SVG、真原理图预览、BOM、KiCad ZIP、Gerber/钻孔/制造文件

> **内部资料警告**：`docs/obsidian/` 含公网 IP、飞书内部链接、成员姓名和工作日志。默认仅本地/团队内部使用，不要公开或外发；公开前先脱敏并移除 `.workbuddy/`。

## 已知口径与限制

- **绑定与配网**：App 先做服务端绑定（设备 ID + 绑定码），随后通过 BLE 把家庭 WiFi 写入设备 NVS；协议与验证状态见 [`docs/device-management/provisioning.md`](docs/device-management/provisioning.md)。SoftAP 仅作设备连不上 WiFi 时的兜底。
- **前端形态**：旧文档写「小程序」；最终口径是 **Flutter App**。
- **水质分级**：按原型统一为「优/一般/偏高」，阈值默认 300/500 ppm；历史文档若写「好/中/差」为旧口径。
- **P7 设备入口**：可操作原型里 `device()` 没有入口；App 补了首页右上和设置页两个入口。
- **语音**：PRD 要求真实录音/上传/转码/试听；当前只开放内置选择和文字稿保存，录音/上传/播放链路尚未接入。
- **真实 API**：App API `/api/v1/app` 与每用户 MQTT app state 已实现；App 启动先进入首页，需要账号的操作再做邮箱验证码登录（免密，未注册自动建号；账号体系见 [`docs/device-management/accounts.md`](docs/device-management/accounts.md)）。接口字段见 [`docs/device-management/app-api.md`](docs/device-management/app-api.md)。
- **验证码邮件**：登录/认领验证码邮件走 `SMTP_*`（本机 lab 用 QQ 邮箱），正文为「科幻手账」HTML 模板 + 纯文本兜底 + 内嵌吉祥物图（`cid:mascot-cup`）；样式、预览与 WorkBuddy/Agent Mail 通道结论见 [`docs/design/email-template.md`](docs/design/email-template.md)。
- **iOS 构建**：`flutter build ios --simulator` 受 Flutter 3.44.2 + Xcode 27 的 `lipo` 多架构兼容问题影响；用 `flutter run -d <UDID>` 验证。
- **Android**：已生成平台目录，未验证构建；debug manifest 已放行明文与 INTERNET。
- **App 不做**：多人/家庭共享、多设备管理、云端长期历史/导出、消息推送、语音唤醒、真实设备 BLE 链路；语音录音/播放尚未接入。
- **设备管理后台**：已实做 MQTT 设备链路、在线信息、固件与远程 OTA；App 业务 API 在 `/api/v1/app`，管理端在 `/api/v1/admin`，设备固件下载在 `/api/v1/device`。

## 开发命令

```bash
flutter analyze                 # 0 issues
flutter test                    # 65 项通过；wifi_setup 3 项为基线已知失败（与界面改造无关）
flutter run -d <UDID>           # iOS 模拟器
```

测试覆盖：模型边界（水质分级/时段合并/喝水计数/坐姿统计/语音库/提醒五道闸）、设置校验与回滚、首开绑定页、首页数据、4 Tab、周标签与真实日期一致、图标按钮语义与 44pt 目标、空态、测量中/结果、表单行内校验、App API snake_case 映射/错误处理、主题对比度（正文/按钮 ≥ 4.5:1、大号指标与图标 ≥ 3:1、科技数据层 `techInk` ≥ 4.5:1 / `techLine` ≥ 3:1）与手绘描边路径确定性。测试数据由 `test/helpers/` 下的测试替身提供，不进入产品构建。

## 坐姿摄像头算法验证（tools/posture_lab）

硬件没回来前，先用 Mac 摄像头 + MediaPipe 验证坐姿算法。它是独立的 Python 工具，不是 Flutter App 的一部分，也不改 `lib/` 的生产链路。

- 工具说明、验证协议、数据 schema、限制：`tools/posture_lab/README.md`
- 安装：`cd tools/posture_lab && python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt && bash download_model.sh`
- 单元测试：`cd tools/posture_lab && .venv/bin/python -m pytest -q`（11 项）
- 带窗口采集：`.venv/bin/python posture_lab.py --subject S01 --distance 60 --lighting office`
- 浏览器预览：`cd tools/posture_lab && python3 -m http.server 8765 --bind 127.0.0.1`，Safari 打开 `http://127.0.0.1:8765/posture_demo.html`
- 默认只记录关键点/角度/标签，不保存图像、不上传；`--record-video` / `--save-error-frames` 为显式 opt-in。
- 笔记本视角的结论只代表「笔记本视角」；产品立板需按 200 mm / 40–60 cm / 0–10° 机位复测。

## 分离式摄像头（camera-v1，阶段 1）

- 硬件：无摄像头主控板（新款型号 `bottle-v2`，主控固件待新板引脚确认）+ 独立摄像头板
  `camera-v1`（ESP32-S3-N16R8 CAM V2 + OV3660/OV2640，独立供电、独立联网）。
- 固件：`tools/hardware_lab/firmware/camera-v1/`（1.0.0，仅取帧 / WiFi / BLE / MQTT，无传感器），
  烧录清单 `tools/provision/manifests/camera-v1.json`；相机引脚默认沿用旧板 ESP32-S3-EYE 映射，
  **待新板实物核对**，详见固件 README。
- 接入：管理端「设备接入」用 `camera-v1` 创建任务并预写 WiFi → 工位烧录上线 → 主设备详情
  「摄像头」卡片关联。摄像头是独立 Device（独立 device_id / MQTT 一机一密 / IP），不绑定 App 账号。
- 实时画面：`/api/v1/app/posture/live` 优先从关联摄像头 IP 取帧（`X-Camera-Source: camera`）；
  未关联时旧一体板保持 `board`。App 同步支持型号/固件/摄像头展示，局域网扫描识别
  `camera-v1` 并按摄像头设备 ID 匹配。
- 本阶段未做：`bottle-v2` 主控固件与主控远程抓拍、真实固件 OTA、按 MAC 自动选固件/登记角色、
  自动关联、App 摄像头 BLE 配网。完整约定与验收见
  [`docs/design/separate-camera.md`](docs/design/separate-camera.md)。

## 添加设备：蓝牙自动识别设备 ID

- 管理端「设备接入 → 新建设备接入任务」会自动生成设备 ID（`sb-` + 8 位十六进制，可修改
  或重新生成）；整片烧录时连同 WiFi、一机一密写入 NVS `prov/device_id`。
- App「添加设备」主流程不再显示可编辑的设备 ID 输入框：点「扫描附近设备」→ 选择
  `SB-S3-XXXX` → App 读取 BLE info 特征（`6f2a0004-…`）并显示识别出的设备 ID；进入
  WiFi 配网后自动选中同一台 BLE 设备。读不到 `device_id` 会明确提示重新整片烧录。
- 1.0.9 起水杯连上 NVS WiFi 后会关闭 BLE 广播：已联网设备点「设备已联网？在局域网查找」，
  App 扫描当前网段的 `/status` 取得 `device_id` 后直接认领。摄像头 `SB-CAM-*` 会被水杯
  添加流程跳过（摄像头由管理端关联到主设备）。
- 旧设备或开发兜底仍保留折叠的「手动输入设备 ID / 旧设备绑定码」。

## 硬件模拟环境（Hardware Lab）

虚拟硬件使用 Wokwi 网页项目：

- Wokwi 网页项目：[`desk-dock-s3`](https://wokwi.com/projects/482635302091211777)；本地 `diagram.json` + `sketch.ino` 在 `tools/hardware_lab/firmware/desk-dock-s3/`。
- Wokwi for VS Code / CLI 实时串口：`tools/hardware_lab/wokwi_vscode/`（VS Code RFC2217 `localhost:4000`，或 `run_cli.sh`）。
- 串口桥：Wokwi 网页串口日志/真板 USB → `sb-sim bridge` → MQTT 设备；Wokwi 网页不直连本机 MQTT。
- 云端 MQTT 假设备：`tools/device_sim`（`sb-sim run`，`desk-dock-s3` / legacy `bottle-base-c3` profile）。
- 真实 S3 两块板：`tools/hardware_lab/firmware/desk-dock-s3`、`bottle-base-s3`；C3 仅 legacy。
- 摄像头：`tools/posture_lab`。
- 一键入口：`tools/hardware_lab/scripts/lab.sh`（`up` / `sim dock|base` / `bridge` / `e2e` / `status`）。
- **当前本机已切到真机模式**：后台只保留 `s3cam-posture-01`（显示名「智能水杯真机」），不要再启动下面的 `sim dock/base`。真机启动：

```bash
./tools/hardware_lab/scripts/lab.sh up
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id s3cam-posture-01 --model desk-dock-s3 --name 智能水杯真机 \
  --source stdin --hold --presence --synthesize-hello \
  --weight-url http://192.168.2.174:81 --weight-interval 1 --heartbeat-interval 3 \
  --calibration-error-g 0.1 --no-water --drink-detect
```

以下为模拟器回归命令（当前真机模式不要启动）：

```bash
./tools/hardware_lab/scripts/lab.sh up
./tools/hardware_lab/scripts/lab.sh sim dock --demo-events
./tools/hardware_lab/scripts/lab.sh sim base

# Wokwi 网页：运行后保存 SBJSON 串口日志，再回放
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:/tmp/wokwi-dock.log --replay-delay-ms 200 --hold

# Wokwi for VS Code：RFC2217 实时串口（模拟器标签页保持可见）
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source serial:rfc2217://localhost:4000 --idle-timeout 60 --hold

# App 数据链路 E2E（验证码登录；首次登录自动建号，管理端轮换绑定码）
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 \
  --email e2e-app@test.dev --email-code "$APP_EMAIL_CODE" \
  --admin-email "$ADMIN_EMAIL" --admin-code "$ADMIN_CODE" --timeout 90
```

完整调研结论、接线/线束、数据链路与验收清单：[`docs/hardware-simulation/`](docs/hardware-simulation/README.md)；Wokwi 网页指南：[`wokwi-web.md`](docs/hardware-simulation/wokwi-web.md)。

真实 S3 接线：[`real-dock-s3-wiring.svg`](docs/hardware-simulation/real-dock-s3-wiring.svg)、[`real-base-s3-wiring.svg`](docs/hardware-simulation/real-base-s3-wiring.svg)；上板指南：[`real-hardware-guide.md`](docs/hardware-simulation/real-hardware-guide.md)。全部 ESP32 统一 S3，C3 仅 legacy。

## 版本

`App 0.5.2+6` · 分离式摄像头阶段 1：`camera-v1` 独立摄像头固件与型号 / OTA 目标 · 主设备关联摄像头（管理端设备详情）· 实时画面改用关联摄像头 IP 并区分来源 · App 型号/固件/摄像头展示与局域网按摄像头 ID 匹配 · 添加设备蓝牙自动识别设备 ID（免手填；已联网设备支持局域网发现）· 管理端接入任务自动生成设备 ID · 2026-12-28
`App 0.5.1+5` · 摄像头缺失时固件继续启动并上报 `camera_unavailable`（1.0.9 候选，板上 1.0.8）· 调试版实时画面可回退电脑相机（仅预览、不落盘）· Windows 固件下载 400、WiFi 配网测试超时、局域网地址与 MQTT 跟随切换、本地后端启动修复 · 2026-12-28
`App 0.5.0` · 视觉二次打磨：手绘保留、质感精致化（单线描边轻阴影、纸纹减噪、字阶收紧、Tab 下划线指示器）+ 首页/提醒/语音/设置/登录重排 · 2026-12-18
`App 0.5.0+4` · 科幻手账（V3）：靛蓝/青色精密笔触数据层（方格纸、HUD 角标、扫描线、示波器折线、刻度环）、6 张科技融合英雄插画、图表升级与全页面接入 · 2026-12-18
`App 0.4.0` · 全套手绘手账风视觉（WorkBuddy 生图手绘图标/吉祥物/插画/App 图标 + 霞鹜文楷 + 笔绘描边与纸纹）· 2026-12-17
`App 0.3.0`（`yoki`）· 安卓原生 WiFi 扫描 · 蓝牙/录音运行时权限 · 服务器地址自动切换（候选地址+网段扫描+重新检测）· 换机自动接回已绑设备 · 管理后台验证码记录页 · 2026-12-15
`App 0.2.0`（合并 `yoki`）· 录音与语音改名 · WiFi 查询/配网 · 坐姿截图回看 · TDS 未入水暂停检测 · 2026-12-14
`v0.1.0`（tag，`main`）· 单一 iOS 设计系统 · 真实设备数据 · 2026-12-13
`设备管理后台 0.2.0` · FastAPI + Next.js + MQTT OTA + App 数据联通 · 2026-12-06

内部资料，未授权公开。App 与材料默认仅本地/团队内部使用。
