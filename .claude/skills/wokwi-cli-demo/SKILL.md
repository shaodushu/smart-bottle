---
name: wokwi-cli-demo
description: 用 Wokwi CLI 固件仿真经 sb-sim bridge 接入后端，替代 sb-sim 假设备；含构建、场景、起停与排障。
---

# Wokwi CLI 固件仿真演示

## 何时使用

- 演示时要求设备在线、重量、水质、喝水事件来自 **Wokwi 固件**，而不是 `sb-sim run` 假设备。
- 需要把 Wokwi 仿真作为一台普通 MQTT 设备接进本机 lab 或腾讯云后端，并让 App/管理端看到它。

不适用：需要真实摄像头坐姿、真实音频、真实传感器精度。Wokwi 没有摄像头和音频，这两类由 bridge 补。

## 入口

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/wokwi_cli/run_demo.sh <setup|build|start|stop|status|logs>
```

目录：

- `tools/hardware_lab/wokwi_cli/platformio.ini`：编译 `firmware/desk-dock-s3/sketch.ino`
- `demo.scenario.yaml`：Wokwi 自动化（电位器 + HX711 重量变化）
- `run_demo.sh`：启动/停止 Wokwi CLI + `sb-sim bridge` 守护循环
- `wokwi.toml`：指向 PlatformIO 产物
- `README.md`：完整说明

## 前置检查

```bash
command -v wokwi-cli
echo ${WOKWI_CLI_TOKEN:+token-set}   # 不打印 token
```

- `WOKWI_CLI_TOKEN` 只放在环境变量，不写文件、不提交。
- `wokwi-cli` 不在 PATH 时设置 `WOKWI_CLI=/path/to/wokwi-cli`。
- PlatformIO 不在 PATH 时：
  - 运行 `run_demo.sh setup` 在 `.venv` 安装，或
  - `PIO_BIN=/path/to/pio run_demo.sh build`。
- 首次 `build` 会下载 ESP32 工具链（数 GB）。

## 标准流程

```bash
export WOKWI_CLI_TOKEN=...
./tools/hardware_lab/wokwi_cli/run_demo.sh setup   # 首次
./tools/hardware_lab/wokwi_cli/run_demo.sh build   # 改固件后
./tools/hardware_lab/wokwi_cli/run_demo.sh start
./tools/hardware_lab/wokwi_cli/run_demo.sh status
```

本机默认：

- 设备 `wokwi-dock-01`，模型 `desk-dock-s3`
- MQTT `127.0.0.1:1883`
- 缺 `MQTT_DEVICE_PASSWORD` 时从 `deploy/.env` 读取

云端/局域网：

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

设备上线后：

- 管理端设备列表/详情出现 `wokwi-dock-01`
- App 用 `--dart-define=API_DEVICE_ID=wokwi-dock-01` 可直接绑定
- App 的喝水/水质/坐姿/提醒页均有数据

## 数据边界

| 数据 | 来源 |
| --- | --- |
| 在线/心跳/重量/TDS/浊度/水温 | Wokwi 固件 |
| 喝水事件 | Wokwi 固件（HX711 重量下降） |
| 测水质/坐姿抽查命令结果 | bridge 用最新遥测合成 |
| 坐姿记录 | bridge 每 20 s 合成 |
| 提醒回执 | bridge 模拟设备回执 |

## 关键事实与坑

- **Wokwi 免费 CI 单次 5 分钟**。脚本用守护循环每 5 分钟自动重启；App 可能短暂离线再恢复。
- **免费 CI 有月度分钟配额**。用完后 CLI 报 `API Error: You used up your Free plan monthly CI minute quota`，脚本连续失败 3 次会退出；需升级或等配额重置，不要再反复重试消耗。
- Wokwi CLI **不编译** Arduino；必须先用 PlatformIO 编译，`run_demo.sh build` 已处理。
- 电位器场景控制名是 **`position`（0–1）**，不是 `value`；`value` 是 diagram.json 的 0–1023 属性。
- HX711 场景控制是 `control: load`，单位 **kg**；0.420 → 0.300 产生约 120 g 喝水。
- 固件心跳间隔由 `platformio.ini` 的 `-DHEARTBEAT_INTERVAL_MS=3000` 控制。
- ESP32 固件同时写 `Serial` 和 `Serial0`，CLI 会抓两遍；bridge 已丢弃 0.5 s 内的重复行。
- 同一个 `DEVICE_ID` 只能有一个 bridge/Wokwi CLI 实例，否则 client-id 冲突会反复断线；先 `stop`。
- Wokwi 在线项目与仓库源码不自动同步；CLI 用的是仓库源码编译产物。

## 验收

```bash
./run_demo.sh status
# 管理端/App 看到 wokwi-dock-01 在线
# 首页重量随 HX711 场景变化，水质 72 ppm 好，喝水计数增长
# 坐姿/提醒页有 bridge 合成数据
```

停止：

```bash
./tools/hardware_lab/wokwi_cli/run_demo.sh stop
```

## 相关

- `tools/hardware_lab/firmware/desk-dock-s3/`
- `tools/device_sim/sb_sim/bridge.py`
- `docs/hardware-simulation/README.md`
- `docs/device-management/app-api.md`
