# Wokwi VS Code / CLI live bridge

用 Wokwi for VS Code 的 **RFC2217 串口**（或 Wokwi CLI stdout）把实时固件数据送进 `sb-sim bridge`，比网页串口日志回放更接近真实虚拟设备。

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

- **Wokwi 网页/VS Code/CLI**：必须。模拟器只输出串口，后端/App 只认 MQTT；`sb-sim bridge` 负责串口 → MQTT。
- **真实设备直连 Wi-Fi MQTT**：不需要 bridge，固件开 `USE_WIFI_MQTT=1` 直接连 broker。
- **真实设备只输出 USB/串口**：需要 bridge；也可以改固件直连 MQTT。
- `--idle-timeout 60`：串口 60 秒没有新数据就主动下线；Wokwi 标签页隐藏会暂停仿真，不要切走太久。0 表示关闭，默认 60 秒。

## 串口桥

`sb-sim bridge --source serial:rfc2217://localhost:4000` 由 pyserial 的 `serial_for_url` 支持；也支持普通 `/dev/cu.usbmodem...`。

## 边界

- 模拟器标签页不可见时 VS Code 会暂停；这是 Wokwi 的行为。
- Wokwi 没有 ADS1115/OV2640/音频；TDS/浊度用 ESP32 ADC + 电位器模拟，真实硬件看 `docs/hardware-simulation/real-hardware-guide.md`。
- VS Code 的 diagram 编辑器可编辑性取决于 license 等级。
