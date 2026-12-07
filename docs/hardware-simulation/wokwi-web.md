# Wokwi 网页固件仿真

Wokwi 文档：<https://docs.wokwi.com/>

本仓库用 **Wokwi 网页项目**做虚拟硬件，不使用 Wokwi CLI/CI（避免 token/配额依赖）。

## 项目

- S3 桌面基座：<https://wokwi.com/projects/482635302091211777>
- C3 检测底座（legacy）：<https://wokwi.com/projects/482635315631474689> — 真实/虚拟主线统一 ESP32-S3，C3 只作历史参考。

本地文件：

- `tools/hardware_lab/firmware/desk-dock-s3/diagram.json`
- `tools/hardware_lab/firmware/desk-dock-s3/sketch.ino`
- `tools/hardware_lab/firmware/desk-dock-s3/libraries.txt`
- `tools/hardware_lab/firmware/bottle-base-c3/`（legacy）

## 运行

1. 打开上面的 S3 项目，或新建 **ESP32-S3 DevKitC-1** 项目；
2. 导入/粘贴 `diagram.json` 和 `sketch.ino`；
3. Library Manager 安装 `libraries.txt` 里的库；
4. Run，Serial Monitor 设为 **115200**；
5. 应看到 `SBJSON:{"type":"hello"...}`、telemetry/heartbeat；
6. 拖动 DS18B20、两个电位器、HC-SR04；HX711 用 Wokwi Automation 的 `load`（或在代码里先写死重量）。

## 串口 → MQTT

Wokwi 网页不能访问本机 MQTT。把串口输出复制/保存为文件（如 `/tmp/wokwi-dock.log`），然后回放：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id wokwi-dock-01 --model desk-dock-s3 \
  --source file:/tmp/wokwi-dock.log \
  --replay-delay-ms 200 --hold
```

App 绑定 `wokwi-dock-01`；管理端核对水质/重量。

也支持真实串口：

```bash
./tools/hardware_lab/scripts/lab.sh bridge \
  --device-id lab-dock-01 --model desk-dock-s3 \
  --source serial:/dev/cu.usbmodem... --hold
```

## 限制

- 网页不能直连本机 MQTT；日志回放是快照/延迟链路，不是实时设备。
- 不做 Wokwi CLI/CI；不保存 token；免费/付费功能以 Wokwi docs 为准。
- Wokwi 没有 ADS1115 官方 part：TDS/浊度用 ESP32 ADC + 电位器模拟；真板走 ADS1115。
- Wokwi 不做 OTA、命令/提醒回执；这些用 `sb-sim run` 或真板 bridge 验证。
- OV2640/摄像头/音频不在 Wokwi 范围；用 `tools/posture_lab` 或真板。

## 相关

- [`README.md`](README.md) 能力矩阵
- [`wiring.md`](wiring.md) 真实 S3 接线
- [`real-hardware-guide.md`](real-hardware-guide.md) 上板指南
