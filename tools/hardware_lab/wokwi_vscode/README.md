# Wokwi VS Code / CLI live bridge

用 Wokwi for VS Code 的 **RFC2217 串口**（或 Wokwi CLI stdout）把实时固件数据送进 `sb-sim bridge`，比网页串口日志回放更接近真实虚拟设备。

## 方案 B：固件直连云 MQTT（不需要 bridge）

Wokwi 虚拟 WiFi（`Wokwi-GUEST`，空密码，信道 6）免费，出网走公共网关（只能出站、无 ICMP，TCP/UDP 都支持）。因此固件可以自己连云端 `ws://175.24.165.179:8080/mqtt`（MQTT over WebSocket）：

1. `cp ../firmware/desk-dock-s3/secrets.h.example ../firmware/desk-dock-s3/secrets.h`，填 `MQTT_PASSWORD`（`MQTT_USER=device`，`DEVICE_ID=wokwi-dock-01`；密码在服务器 `deploy/.env` 的 `MQTT_DEVICE_PASSWORD`）。
2. `./build.sh` — `platformio.ini` 的 `-I../firmware/desk-dock-s3` 让 `src/main.cpp` 看到 `secrets.h`，sketch 检测到它就自动 `USE_WIFI_MQTT=1`（用 Arduino core 内置 esp-mqtt，支持 `ws://` URI）。
3. F1 → `Wokwi: Start Simulator`。串口会出现 `# wifi Wokwi-GUEST 10.x.x.x`、`# direct MQTT connected`；管理后台/App 直接看到 `wokwi-dock-01` 上线，`ssid/ip/rssi` 是模拟器真实值，不再需要 `sb-sim bridge`。

要点：

- `MQTT_URI` 支持 `ws://<host>:8080/mqtt` 和 `mqtt://<host>:1883`（真板在 LAN 时用后者）。
- `client_id` 必须等于 `DEVICE_ID`：broker 的 device 角色 ACL 是 `smartbottle/v1/devices/%c/#`。
- LWT 已配置为 retained `status {online:false, reason:"lwt"}`，断线后后台会标离线。
- 固件订阅 `ota/command` 和 `command`：OTA 立即回 `failed/ota_unsupported`（和 bridge 一致，避免任务挂 30 分钟），App 命令回 `ok:false, error:"unsupported_command"`。
- 不要把带真实密码的 `secrets.h` 加进 wokwi.com 网页项目——**网页项目的文件是公开的**。网页端继续用串口回放/bridge。

**验证状态（2026-12-08）**：两种编译模式（有/无 `secrets.h`）均 SUCCESS；用 device 凭证走 `ws://…:8080/mqtt` 已实测 publish hello/status/heartbeat 成功、云端 `devices` 表 `wokwi-dock-01` 的 `fw_version=0.2.0 / rssi=-58 / ssid=Wokwi-GUEST / ip=10.13.37.2` 落库，`ota/command`+`command` 订阅 SUBACK  granted。**尚未**在 Wokwi 模拟器内跑通整条链路：CLI 需要 CI token（`~/.wokwi/user.tok` 是 license，不是 CI token，`API Error: Unauthorized`），需在 VS Code 里手动 Start Simulator 确认。

## VS Code（推荐）

1. 安装 **Wokwi for VS Code** 扩展；F1 → `Wokwi: Request a new License` 获取 30 天个人/开源 license（可续；商业用途需付费）。VS Code 模拟器不受 Wokwi CI 的 50 分钟/月配额限制。
2. 打开本目录 `tools/hardware_lab/wokwi_vscode/`。
3. 首次编译：
   ```bash
   ./build.sh
   ```
4. F1 → `Wokwi: Start Simulator`；**保持模拟器标签页可见**（不可见会暂停/无串口）。
5. 扩展按 `wokwi.toml` 的 `rfc2217ServerPort = 4000` 暴露串口。另一个终端启动桥：
   ```bash
   ./tools/hardware_lab/scripts/lab.sh bridge \
     --device-id wokwi-dock-01 --model desk-dock-s3 \
     --source serial:rfc2217://localhost:4000 --idle-timeout 60 --hold
   ```
6. App 绑定 `wokwi-dock-01`；串口是实时的，不是日志回放。

`diagram.json` 是指向 `../firmware/desk-dock-s3/diagram.json` 的符号链接；`sketch.ino` 在 `build.sh` 中复制为 `src/main.cpp`。

## Wokwi CLI（短时兜底）

CLI 与 VS Code 是两条路径；CLI 仿真在云端，受 50 分钟/滚动 30 天和单次 5 分钟限制。当前账号 51:46/50 分钟已用尽，CLI 会报配额错误；此时只能用 VS Code。

```bash
export WOKWI_CLI_TOKEN=...   # 只放环境变量，不写文件/不提交
./run_cli.sh                 # wokwi-cli stdout -> sb-sim bridge -> MQTT
```

- `WOKWI_TIMEOUT_MS` 默认 300000（5 分钟）。
- 免费配额用尽会失败；不要反复重试消耗。
- 不修改 token、不把 token 写入仓库。

## bridge 必须吗？

- **Wokwi 网页**：必须（网页不能访问本机 MQTT，也没有 `secrets.h`）；`sb-sim bridge` 负责串口 → MQTT。
- **Wokwi VS Code / 真板**：不需要——放了 `secrets.h` 固件就直连云 broker（见上「方案 B」），串口照常输出 `SBJSON` 方便调试。
- **只输出 USB/串口、不联网**：需要 bridge。
- `--idle-timeout 60`：串口 60 秒没有新数据就主动下线；Wokwi 标签页隐藏会暂停仿真，不要切走太久。0 表示关闭，默认 60 秒。

## 串口桥

`sb-sim bridge --source serial:rfc2217://localhost:4000` 由 pyserial 的 `serial_for_url` 支持；也支持普通 `/dev/cu.usbmodem...`。

## 边界

- 模拟器标签页不可见时 VS Code 会暂停；这是 Wokwi 的行为。
- Wokwi 没有 ADS1115/OV2640/音频；TDS/浊度用 ESP32 ADC + 电位器模拟，真实硬件看 `docs/hardware-simulation/real-hardware-guide.md`。
- Wokwi 公共网关只能出站、不支持 ICMP；连本机/局域网要付费 Private Gateway（方案 B 不需要）。
- VS Code 的 diagram 编辑器可编辑性取决于 license 等级。
