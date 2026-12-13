---
name: start-app
description: 在本机启动 smart-bottle Flutter App 真实模式：headless iOS 模拟器 + Xcode 27 DeviceHub 看画面、连本机后端、登录绑定与验收。
user-invocable: true
---

# 启动 App（真实模式，本机）

2026-12-11 实测环境：Xcode 27.2（27B52）+ iOS 27.0 runtime，iPhone 18 Pro 模拟器，bundle id `com.shaodushu.smartBottle`。本机模拟器是 **headless** 的，没有旧版 Simulator.app —— 画面用 **DeviceHub** 看。

## 1. 起本机后端

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh up
curl -fsS http://127.0.0.1:8080/healthz        # 200 即可
```

管理端 <http://127.0.0.1:3000>；网关/接口 <http://127.0.0.1:8080>。

坐姿/称重/TDS 实时数据需要真板 bridge（见 `start-hardware` 技能）。注意 `/stream` 约 8–9 分钟会静默断开，日志 `camera read failed; stopping`；重起新会话 + 新 bridge 即可，`curl /jpg` 正常说明板子没坏。

## 2. 启动模拟器 + App

```bash
# 1) 打开模拟器画面（Xcode 27 的新设备窗口）
open /Applications/Xcode.app/Contents/Applications/DeviceHub.app

# 2) 运行 App（首次会 build + install + launch）
cd /Users/baymax/Code/smart-bottle
UDID=$(xcrun simctl list devices booted | grep -Eo '[0-9A-F-]{36}' | head -1)
flutter run -d "$UDID" --debug \
  --dart-define=USE_MOCK=false \
  --dart-define=API_HOST=127.0.0.1 \
  --dart-define=API_PORT=8080 \
  --dart-define=API_DEVICE_ID=s3cam-posture-01
  # 首次绑定才需要；设备已绑到当前账号可省略（当前实测启动就是省略的）
  # --dart-define=API_BIND_CODE=<管理端设备详情里的当前绑定码>
```

要点与坑（均已实测）：

- `flutter build ios --simulator` 在 Xcode 27 会报 `Failed to copy Flutter framework`（arch 检查 bug）；**直接用 `flutter run -d <udid>`** 正常。
- **不带 `--dart-define=USE_MOCK=false` 的 `flutter run` 会静默启动 Mock 模式**：用户显示「王鱼」、今日喝水 470 ml、水质 138 ppm，即使沙盒里还有 `posture-demo` 的真实 session。核对真实模式首屏应是「坐姿演示」、当前真实喝水数、水质显示 TDS 读数（当前 TDS 已接入；若显示「未测」查 bridge 是否带 `--tds-url`）。看到王鱼/470/138 ppm 就是 mock，重跑并带全 USE_MOCK/API_HOST/API_PORT/API_DEVICE_ID。
- `flutter emulators --launch apple_ios_simulator` 会报 `Could not find Simulator app`：Xcode 27 已移除 Simulator.app，DeviceHub 是新的设备窗口。
- DeviceHub 左侧默认选中的可能是 iPhone 17 Pro（未启动，右侧只有 Start 按钮）；**要点正在运行的那台（如 iPhone 18 Pro）**，右侧才是实时画面。右上角有缩放。
- App 装在 headless 模拟器里也能跑；随时截图：`xcrun simctl io booted screenshot /tmp/app.png && open /tmp/app.png`。
- 停止：`xcrun simctl terminate booted com.shaodushu.smartBottle`；清数据重装：`xcrun simctl uninstall booted com.shaodushu.smartBottle`。

## 3. 登录与绑定

正常流程：App 内邮箱+密码登录 → 添加设备 → 输入设备 ID + 绑定码。绑定码在管理端 <http://127.0.0.1:3000>（或网关 <http://127.0.0.1:8080>）的「设备详情」。

自动化/无法手输时（登录页没法脚本点键盘），用注入 session 的方式：

1. 注册测试账号：
   - `POST /api/v1/app/auth/email-code` `{email,purpose:"register"}`
   - 未配 SMTP 时验证码写日志：`docker logs sb-backend --since 60s 2>&1 | grep 验证码`
   - `POST /api/v1/app/auth/register` `{email,code,password,display_name}` → 返回即 App 的 `AuthSession` JSON（token / expires_at / user / mqtt）。
2. 把该 JSON 写进 App 沙盒 plist 的 `flutter.sb.auth.v1`（App 必须先 terminate）：
   ```bash
   container=$(xcrun simctl get_app_container booted com.shaodushu.smartBottle data)
   # <container>/Library/Preferences/com.shaodushu.smartBottle.plist
   # 用 plistlib（Python）或 plutil 写入；值就是上面的 JSON 字符串
   ```
   **`xcrun simctl spawn booted defaults write com.shaodushu.smartBottle ...` 写不到 App 沙盒（实测无效）**，必须写容器的 plist。
3. 冷启动：`xcrun simctl launch booted com.shaodushu.smartBottle`。带有 `API_DEVICE_ID`/`API_BIND_CODE` 时 bootstrap 会自动绑定并进首页。

绑定语义：成功后**绑定码立即轮换**，旧码失效；一台设备只能属于一个账号，换账号先 `DELETE /api/v1/app/devices/{id}` 解绑（或用当前账号重绑，自己的设备幂等 200、不校验绑定码）。注意 `API_DEVICE_ID` 会在本地未绑定时触发自动绑定；解绑后重启若仍带这个参数，会再次尝试绑定（没有有效 `API_BIND_CODE` 会失败并打 bootstrap 日志）。解绑/换账号演示时去掉 `API_DEVICE_ID`，或传管理端当前的绑定码。

## 4. 验收

- App 首页能看到真实数据：设备「在线」、最近一次坐姿分数/时间、喝水/提醒计数。
- posture_lab 每 20 秒一轮；新一轮到达后 App 首页坐姿分会经每用户 MQTT state 实时更新（实测 94 → 88）。
- 管理端 <http://127.0.0.1:3000>：设备在线、今日坐姿卡片、最近活动。
- 后端库快速核对：
  ```bash
  docker exec -i sb-backend python - <<'EOF'
  import sqlite3
  con=sqlite3.connect('/data/app.db'); cur=con.cursor()
  print(list(cur.execute("select u.email, d.device_id from user_devices d join app_users u on u.id=d.user_id")))
  print(list(cur.execute("select kind,score,occurred_at from posture_records where device_id='s3cam-posture-01' order by id desc limit 5")))
  EOF
  ```

## 关联

- 真机硬件/bridge：`start-hardware` 技能。
- 硬件/坐姿细节：`hardware-lab` 技能。
- 相机与 bridge 细节：`docs/hardware-simulation/real-hardware-guide.md` §5。
