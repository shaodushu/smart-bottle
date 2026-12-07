# Wokwi CLI 固件仿真 → 虚拟设备

把 **Wokwi 里的固件仿真**经 `sb-sim bridge` 接进后端，让它像普通 MQTT 设备一样出现在管理端和 App 里。设备在线、心跳、重量、水质、喝水事件来自 Wokwi 固件，不再依赖 `sb-sim run` 假设备。

## 数据边界

| 数据 | 来源 |
| --- | --- |
| 在线/心跳/重量/TDS/浊度/水温 | Wokwi 固件 `heartbeat` |
| 喝水事件 | Wokwi 固件（HX711 重量下降检测） |
| 测水质 / 坐姿抽查命令结果 | bridge 用 Wokwi 最新遥测合成 |
| 坐姿记录 | bridge 每 20 秒合成（Wokwi 无摄像头） |
| 提醒回执 | bridge 模拟设备回执（Wokwi 无音频） |

Wokwi 没有摄像头和音频，坐姿/提醒回执必须由 bridge 补；设备与水质数据是真实固件产出。

## 前置

1. `wokwi-cli` 在 PATH 中（或设置 `WOKWI_CLI` 指向二进制）。
2. `WOKWI_CLI_TOKEN` 已 export（Wokwi CI Dashboard 创建；不要提交到仓库）。
3. PlatformIO：脚本可用 `setup` 在本地 `.venv` 安装，或设置 `PIO_BIN` 指向已有 `pio`。
4. 首次编译会下载 ESP32 工具链（数 GB）；后续复用 `~/.platformio` 缓存。

## 快速开始（本机 lab）

```bash
cd /Users/baymax/Code/smart-bottle

export WOKWI_CLI_TOKEN=...          # 不要写进文件/提交
./tools/hardware_lab/wokwi_cli/run_demo.sh setup   # 首次
./tools/hardware_lab/wokwi_cli/run_demo.sh build   # 首次/改了固件后
./tools/hardware_lab/wokwi_cli/run_demo.sh start
./tools/hardware_lab/wokwi_cli/run_demo.sh status
```

- 默认设备 ID `wokwi-dock-01`，模型 `desk-dock-s3`。
- 默认连本机 `127.0.0.1:1883`；脚本在缺 `MQTT_DEVICE_PASSWORD` 时读取 `deploy/.env`。
- 启动后管理端/App 应出现 `wokwi-dock-01`。

## 云端/局域网

导出目标 broker 和设备密码，再 start：

```bash
export MQTT_HOST=<PUBLIC_HOST>
export MQTT_PORT=8080
export MQTT_TRANSPORT=websockets
export MQTT_WS_PATH=/mqtt
export MQTT_DEVICE_USERNAME=device
export MQTT_DEVICE_PASSWORD=<设备 MQTT 密码>
export DEVICE_ID=wokwi-dock-01
./tools/hardware_lab/wokwi_cli/run_demo.sh start
```

云端设备密码在服务器 `deploy/.env`，不要把值写进仓库。App 若使用固定设备 ID，重新构建时传 `--dart-define=API_DEVICE_ID=wokwi-dock-01`。

## 起停

```bash
./run_demo.sh status    # 循环/CLI/bridge + 最近日志
./run_demo.sh stop      # 停本脚本启动的进程
./run_demo.sh logs      # tail -f
```

## 场景与数据

`demo.scenario.yaml` 控制 Wokwi 外设：

- 电位器：`control: position`，取值 `0.0`–`1.0`。当前 `pot_tds`/`pot_turb` = `0.05`，对应约 72 ppm、0 NTU（好水）。
- HX711：`control: load`，单位 kg。场景在 0.420 kg 和 0.300 kg 间切换，固件检测到约 120 g 下降后发 `drink` 事件。
- 固件心跳间隔由 `platformio.ini` 的 `-DHEARTBEAT_INTERVAL_MS=3000` 控制；默认源码是 30 s。

## 已知限制

- **Wokwi 免费 CI 单次仿真 5 分钟**。`run_demo.sh` 用守护循环自动重启；重启期间 App 可能短暂显示离线，属正常。
- **免费 CI 有月度分钟配额**。用完后 Wokwi CLI 报 `API Error: You have used up your Free plan monthly CI minute quota`，脚本连续失败 3 次会停止；需要升级 Wokwi 计划或等配额重置。
- Wokwi 在线项目与本地源码是两份副本；`build` 用的是本仓库 `firmware/desk-dock-s3/sketch.ino`，不会自动更新 wokwi.com 上的项目。
- `wokwi-cli` 只仿真预编译固件，不编译 Arduino；`build` 用 PlatformIO 完成编译。
- ESP32 固件会同时写 `Serial` 和 `Serial0`，Wokwi CLI 两路都抓，因此 bridge 会丢弃 0.5 s 内的完全重复行。
- Token 只在环境变量里；脚本与仓库不保存 token。
