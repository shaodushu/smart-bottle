# 喝一杯水 · 桌面健康助手

> 以水杯为入口的桌面健康助手：自动记录喝水、坐姿抽查、水质筛查，并用一句有性格的话提醒你。
> 本仓库是 **Flutter App**，由 Obsidian 项目「智能饮水瓶 / 桌面健康助手」的 PRD、HTML 原型与硬件材料实现而来。

当前版本是 **可运行的 UI 原型 + 真实设备数据联调版**：
- P0 配网 + P1–P8 八个业务页
- S1–S7 状态稿（首日空态、离线、演示模式、测量中/超时、配网失败、语音审核失败、喝水空态）
- 互动版 / 极简版两套视觉，一键切换
- 默认 Mock 数据跑通全部页面；`USE_MOCK=false` 时从 `/api/v1/app` 取设备/水质/喝水/坐姿/提醒/设置/语音，并通过 MQTT over WebSocket 订阅后端 app state 实时刷新

## 截图

| 互动版首页 | 极简版首页 |
| --- | --- |
| ![互动版首页](docs/screenshots/02-home-vibe.png) | ![极简版首页](docs/screenshots/11-home-minimal.png) |

| 喝水记录 | 水质 |
| --- | --- |
| ![喝水记录](docs/screenshots/03-drink.png) | ![水质](docs/screenshots/06-water.png) |

| 提醒与语音 | 新建语音 |
| --- | --- |
| ![提醒与语音](docs/screenshots/05-remind.png) | ![新建语音](docs/screenshots/07-voice.png) |

| 设备 | 设置 |
| --- | --- |
| ![设备](docs/screenshots/08-device.png) | ![设置](docs/screenshots/09-settings.png) |

更多截图（配网、坐姿、状态预览、极简版喝水/设置）在 [`docs/screenshots/`](docs/screenshots/)。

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

首次启动会进 P0 配网页；可以点「跳过，先看演示数据」直接进入首页。

开发验收参数（不输密码、直接看某个页面）：

```bash
flutter run -d <UDID> --dart-define=SKIP_ONBOARDING=true
flutter run -d <UDID> --dart-define=SKIP_ONBOARDING=true --dart-define=START_ROUTE=/drink
flutter run -d <UDID> --dart-define=SKIP_ONBOARDING=true --dart-define=START_THEME=minimal
```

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
| P0 添加设备 `/add-device` | SoftAP 引导、Wi-Fi 表单、2.4G 校验、连接中/成功/失败、重试、重新进入配网、跳过 |
| P1 首页 `/home` | 问候、mascot 吐槽、喝水环、坐姿/水质/提醒三行、测一次水质、设备状态脚注 |
| P2 喝水记录 `/drink` | 日期回看、7 日柱状、次数/总量、四类事件（喝了/没喝到/加水/离开）、空态 |
| P3 水质 `/water` | 当前读数、分级、趋势、测一次、测量中/超时/无效/离线、历史记录 |
| P4 坐姿 `/posture` | 下次抽查、三格统计、最近 10 条、含胸/坐直、抽查动作 |
| P5 提醒 `/remind` | 喝水/坐姿分段、场景开关、间隔/轮数、生效时段、免打扰、每日上限、当前语音、语音库 |
| P6 语音 `/voice` | 内置/文字/录音/上传四来源、60 字上限、试听前置、保存审核、失败保留输入 |
| P7 设备 `/device` | 在线/心跳、重量、音量、静音、空杯归零、砝码校准、演示模式、重新配网、解绑 |
| P8 设置 `/settings` | 主题、目标、间隔、含胸轮数、场景开关、生效时段、免打扰、水质阈值、设备、状态预览 |
| 状态预览 `/debug/states` | S1–S7 与失败路径一键进入；调试覆盖不持久化 |

底部 4 Tab：首页 / 喝水 / 坐姿 / 提醒。水质从首页水质行进入，设备与设置从首页右上进入，语音编辑从提醒页进入。

## 架构

```text
lib/
├── main.dart / app.dart          # 启动、MaterialApp.router、主题切换
├── config/                       # AppConfig、ApiConfig（Mock/API 开关）
├── router/                       # go_router：4 Tab Shell + push 页面
├── theme/                        # AppTokens（ThemeExtension）+ 两套 ThemeData
├── models/                       # 设置、时段、账号、设备、喝水、坐姿、水质、语音、提醒
├── services/
│   ├── repositories/             # SmartBottleRepository + Mock/API 实现
│   ├── provisioning/             # SoftAP 配网客户端（Mock + HTTP 骨架）
│   ├── voice/                    # 试听/审核 Mock 接口
│   ├── storage/                  # SharedPreferences
│   └── mock/                     # 原型种子数据
├── providers/                    # Riverpod StateNotifier 按域拆分
├── screens/                      # P0–P8 + 状态预览 + AppShell
└── widgets/                      # 卡片/按钮/chip/分段/开关/滑杆/环/柱/折线/波形等
```

- 状态管理：`flutter_riverpod 2.6.1`，手写 `StateNotifierProvider`，不生成代码。
- 路由：`go_router 14.8.1`，`StatefulShellRoute.indexedStack` 管 4 Tab；push 页隐藏底栏。
- 主题：`AppTokens extends ThemeExtension`，颜色与形态 token 一起切换；互动版默认，极简版无彩色/无阴影/卡片用线、隐藏 mascot。
- 数据：UI 只依赖 `SmartBottleRepository`；默认注入 `MockSmartBottleRepository`，`USE_MOCK=false` 时注入 `ApiSmartBottleRepository`（REST + 每用户 MQTT state）。
- 账号：邮箱 + 密码登录，注册/找回密码走邮箱验证码；`AuthNotifier` 管会话，token 变化时重建 repository、断开/重连实时通道。Mock 模式自动登录演示账号，不显示登录页。
- 持久化：`sb.settings.v1`、`sb.voices.v1`、`sb.device.v1`、`sb.auth.v1` 存 SharedPreferences；喝水/坐姿/水质历史在 Mock 模式按 Clock 重新生成种子，真实模式从服务端加载。退出登录会清掉与账号绑定的本地数据。

### Mock 与真实 API

`ApiConfig` 用 dart-define 切换：

```bash
flutter run --dart-define=USE_MOCK=false \
  --dart-define=API_HOST=<host> --dart-define=API_PORT=<port> \
  --dart-define=MQTT_WS_URL=ws://<host>:<port>/mqtt
```

真实模式必须先登录：App 用邮箱 + 密码换取 Bearer token 和该账号自己的 MQTT 凭证（dynsec），无需在构建参数里放共享 token。开发便利可用 `API_DEVICE_ID` / `API_BIND_CODE` 自动绑定指定设备（两者都是明文开发参数，不要用于生产分发）。

- 真实公网 IP 不写进 `lib/`、README 或提交信息，只存在于 `docs/obsidian/` 的材料原文；联调用 `--dart-define` 传入。
- 配网地址单独配置：`PROVISIONING_BASE_URL`，默认 `http://192.168.4.1`。
- 真实模式：`GET /api/v1/app/bootstrap` 取全部初始数据；喝水/坐姿/水质/提醒/设置/语音走 REST；MQTT 只订阅 `smartbottle/v1/app/u/{user_id}/{device_id}/state`，不订阅设备 topic，也读不到别的账号。
- 设备绑定：API 模式在添加设备页输入**设备 ID + 绑定码**（绑定码在管理端设备详情查看/轮换）；Mock 模式保留 SoftAP 配网流程。
- 语音的录音、上传、试听、审核仍为 Mock 动画，不接麦克风/文件/音频插件；`VoiceProcessor` 接口已留好。服务端只同步语音元数据与当前选择。
- 喝水判定、坐姿判定不在 App 内实现；提醒由服务端调度器按五道闸下发，App 只展示结果和配置，符合 PRD「设备本地判定、云端判定坐姿、App 薄客户端」的分工。

## Mock 数据

- 用户王鱼；设备「托盘 demo-01」；今日 4/8 次、470 ml；坐姿 7 次 / 坐直 5 / 平均 79；水质 138 ppm；今天提醒 2 次；Wi-Fi WangHome。
- 喝水 7 条事件（喝了 120/90/120/140 ml、没喝到、加了水、离开 34 分）；昨天为空，左箭头即可看到 S7 空态。
- 水质 4 条历史（138/412/260/305 ppm）；语音喝水 4 条 + 坐姿 2 条内置，两场景独立。
- 日期与事件时间相对当前 Clock 生成，不会因为归档日期过期。

## 状态稿与演示路径

设置 → 演示与调试 → 状态预览，可直接进入 S1–S7：

- S1 首日空态：首页 0/8、坐姿/水质空态、灰色 mascot。
- S2 设备离线：全局黄条、数据灰显、测量/抽查禁用。
- S3 演示模式：全局橙条；抽查 1 分钟 / 提醒 2 分钟。
- S4 测量中/超时：进入水质页自动测量，3 秒后按强制路径显示超时。
- S5 配网失败：进入配网页，连接后 2.5 秒失败，表单保留可重试。
- S6 语音审核失败：进入语音页，试听后保存，审核失败但文字保留。
- S7 喝水空态：喝水页 0 次 / 0 ml。

调试覆盖不持久化；「重置演示数据与覆盖」可恢复。

## 设备管理后台（Demo）

仓库新增了与 Flutter App 独立的设备管理后台；App 已可在 `USE_MOCK=false` 下接入同一套数据：

- 后端 `server/`：FastAPI + SQLite + aiomqtt，管理端 API、设备心跳/在线状态、固件与 OTA 状态机。
- 管理后台 `admin/`：Next.js 16 + Ant Design，登录、总览、设备列表/详情、固件上传、升级部署、事件、审计、设备接入说明。
- 设备链路：Mosquitto MQTT（状态/心跳/OTA 指令/进度/结果），固件走短时签名 URL 下载。
- 设备模拟器 `tools/device_sim/`：没有真实固件时验证完整 OTA 链路。
- 部署 `deploy/compose.yaml`：Mosquitto + 后端 + 管理后台 + 网关（8080 对外，管理页与 API 同源）一键起。

快速开始（占位符 `<PUBLIC_HOST>` 用完即填，不要提交真实 IP/密码）：

```bash
cp deploy/.env.example deploy/.env
# 填 SECRET_KEY / ADMIN_PASSWORD / MQTT_PASSWORD / MQTT_DEVICE_PASSWORD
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

- **配网**：旧 PRD/原型写「固件写死 Wi-Fi、本期不做配网」；App 采用项目分工的新口径：**SoftAP 配网本期实做**，Wi-Fi 凭证由 App 直送设备，只支持 2.4G。
- **前端形态**：旧文档写「小程序」；最终口径是 **Flutter App**。
- **水质分级**：按原型统一为「优/一般/偏高」，阈值默认 300/500 ppm；历史文档若写「好/中/差」为旧口径。
- **P7 设备入口**：可操作原型里 `device()` 没有入口；App 补了首页右上和设置页两个入口。
- **语音**：PRD 要求真实录音/上传/转码/试听；当前 Demo 为 Mock 交互，接口预留，后续替换真实 `VoiceProcessor`。
- **真实 API**：App API `/api/v1/app` 与每用户 MQTT app state 已实现；默认仍 Mock，联调传 `USE_MOCK=false` 后邮箱+密码登录（账号体系见 [`docs/device-management/accounts.md`](docs/device-management/accounts.md)）。接口字段见 [`docs/device-management/app-api.md`](docs/device-management/app-api.md)。
- **iOS 构建**：`flutter build ios --simulator` 受 Flutter 3.44.2 + Xcode 27 的 `lipo` 多架构兼容问题影响；用 `flutter run -d <UDID>` 验证。
- **Android**：已生成平台目录，未验证构建；Demo debug manifest 已放行明文与 INTERNET。
- **App 不做**：多人/家庭共享、多设备管理、云端长期历史/导出、消息推送、摄像头实时预览、语音唤醒、真实设备 BLE 链路；语音音频仍 Mock。
- **设备管理后台**：已实做 MQTT 设备链路、在线信息、固件与远程 OTA；App 业务 API 在 `/api/v1/app`，管理端在 `/api/v1/admin`，设备固件下载在 `/api/v1/device`。

## 开发命令

```bash
flutter analyze                 # 0 issues
flutter test                    # 42 项通过（含 API 映射、账号与路由守卫）
flutter run -d <UDID>           # iOS 模拟器
flutter run -d <UDID> --dart-define=SKIP_ONBOARDING=true --dart-define=START_ROUTE=/settings
```

测试覆盖：模型边界（水质分级/时段合并/喝水计数/坐姿统计/语音库/提醒五道闸）、Mock 种子、设置校验与回滚、首开 P0、首页数据、4 Tab、主题切换、S7 空态、测量中/超时、配网失败保留表单、语音审核失败保留输入、App API snake_case 映射/错误处理。

## 坐姿摄像头算法验证（tools/posture_lab）

硬件没回来前，先用 Mac 摄像头 + MediaPipe 验证坐姿算法。它是独立的 Python 工具，不是 Flutter App 的一部分，也不改 `lib/` 的生产链路。

- 工具说明、验证协议、数据 schema、限制：`tools/posture_lab/README.md`
- 安装：`cd tools/posture_lab && python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt && bash download_model.sh`
- 单元测试：`cd tools/posture_lab && .venv/bin/python -m pytest -q`（11 项）
- 带窗口采集：`.venv/bin/python posture_lab.py --subject S01 --distance 60 --lighting office`
- 浏览器 Demo：`cd tools/posture_lab && python3 -m http.server 8765 --bind 127.0.0.1`，Safari 打开 `http://127.0.0.1:8765/posture_demo.html`
- 默认只记录关键点/角度/标签，不保存图像、不上传；`--record-video` / `--save-error-frames` 为显式 opt-in。
- 笔记本视角的结论只代表「笔记本视角」；产品立板需按 200 mm / 40–60 cm / 0–10° 机位复测。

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

# App 数据链路 E2E（需 --password；可自动注册并让管理端轮换绑定码）
cd server && uv run python ../scripts/e2e_app.py --api-base http://127.0.0.1:8080 \
  --email e2e-app@test.dev --password "$APP_PASSWORD" --email-code "$APP_EMAIL_CODE" \
  --admin-password "$ADMIN_PASSWORD" --timeout 90
```

完整调研结论、接线/线束、数据链路与验收清单：[`docs/hardware-simulation/`](docs/hardware-simulation/README.md)；Wokwi 网页指南：[`wokwi-web.md`](docs/hardware-simulation/wokwi-web.md)。

真实 S3 接线：[`real-dock-s3-wiring.svg`](docs/hardware-simulation/real-dock-s3-wiring.svg)、[`real-base-s3-wiring.svg`](docs/hardware-simulation/real-base-s3-wiring.svg)；上板指南：[`real-hardware-guide.md`](docs/hardware-simulation/real-hardware-guide.md)。全部 ESP32 统一 S3，C3 仅 legacy。

## 版本

`App 0.1.0` · Mock / API 双模式 · 2026-12-06
`设备管理后台 0.1.0` · FastAPI + Next.js + MQTT OTA + App 数据联通 · 2026-12-06

内部资料，未授权公开。App 与材料默认仅本地/团队内部使用。
