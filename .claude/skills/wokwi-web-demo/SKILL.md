---
name: wokwi-web-demo
description: 在 smart-bottle 用 Wokwi 网页项目运行 ESP32-S3 固件，保存 SBJSON 串口日志并通过 sb-sim bridge 回放到 MQTT/App；不依赖 Wokwi CLI/CI 配额。
---

# Wokwi 网页固件演示

Wokwi 文档：<https://docs.wokwi.com/>

## 入口

- S3 桌面基座：<https://wokwi.com/projects/482635302091211777>
- 本地：`tools/hardware_lab/firmware/desk-dock-s3/{diagram.json,sketch.ino,libraries.txt}`
- C3 检测底座仅 legacy；真实/虚拟主线统一 ESP32-S3。

## 运行

1. 打开 Wokwi S3 项目，或新建 **ESP32-S3 DevKitC-1** 并导入 `diagram.json` + `sketch.ino`。
2. Library Manager 安装 `libraries.txt` 里的库。
3. Run；Serial Monitor 115200。
4. 应出现 `SBJSON:{"type":"hello"...}`、telemetry/heartbeat。
5. 拖动 DS18B20/电位器/HC-SR04；HX711 用 Automation `load` 或代码写死重量。

## VS Code 实时串口（推荐）

```bash
tools/hardware_lab/wokwi_vscode/build.sh
# Wokwi: Start Simulator，保持标签页可见
lab.sh bridge --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source serial:rfc2217://localhost:4000 --idle-timeout 60 --hold
```

Wokwi for VS Code 的 RFC2217 端口由 `wokwi_vscode/wokwi.toml` 的 `rfc2217ServerPort = 4000` 开启。

## 方案 B：固件直连云 MQTT（VS Code / 真板）

Wokwi 虚拟 WiFi（`Wokwi-GUEST`，空密码，信道 6）免费；公共网关只出站、无 ICMP、TCP/UDP 放行。放 `firmware/desk-dock-s3/secrets.h`（从 `secrets.h.example` 复制）填 `MQTT_URI=ws://175.24.165.179:8080/mqtt`、`MQTT_USER=device`、`MQTT_PASSWORD`、`DEVICE_ID=wokwi-dock-01`（必须等于 client_id），`build.sh` 后 Start Simulator，串口出现 `# direct MQTT connected`，后台/App 直接看到设备，不需要 bridge。1883 公网未放行；连本机/入站才要付费 Private Gateway（不需要）。

## 数据到 App/后端

Wokwi 网页不能访问本机 MQTT，项目文件公开也不能放 `secrets.h`。保存串口日志后：

```bash
cd /Users/baymax/Code/smart-bottle
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:/tmp/wokwi-dock.log \
  --replay-delay-ms 200 --hold
```

App 绑定 `wokwi-dock-01`。

## 边界

- 不用 Wokwi CLI/CI；不保存 token；免费/付费功能以 Wokwi docs 为准。
- 网页不直连本机 MQTT；日志回放是快照/延迟链路。直连云端用 VS Code/真板 + `secrets.h`（方案 B）。
- Wokwi 没有 ESP32-CAM/OV2640/任何 camera part；S3 的 I2S 标 ❌ Not implemented，无 LCD_CAM。相机需求仍 open，付费也不解锁；摄像头用 `tools/posture_lab` / 真板。
- Wokwi 没有 ADS1115/音频/OTA；真板/`sb-sim` 验证其余链路。
- C3 项目仅 legacy。

## 验收

```bash
cd tools/device_sim && .venv/bin/python -m unittest discover -s tests -q
cd server && uv run ruff check app tests && uv run pytest -q
cd admin && npm run lint && npm run build
cd .. && flutter analyze && flutter test
```
