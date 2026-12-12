# Wokwi 网页固件仿真

Wokwi 文档：<https://docs.wokwi.com/>

手搭线路逐步指导见 [`Wokwi接线安装指南.html`](Wokwi接线安装指南.html)（零件对照 + 逐针接线表 + 常见坑）。当前阶段不接 OLED：用 `tools/hardware_lab/firmware/desk-dock-s3/diagram-stage1-no-oled.json`，固件扫不到 0x3C 会打印提示后继续跑；需要本地显示时再切回完整版 `diagram.json`。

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

## VS Code / CLI 实时串口（推荐）

Wokwi 网页只能保存日志回放；需要“真实虚拟设备”效果时，用 **Wokwi for VS Code**：

1. 安装 Wokwi for VS Code，F1 → `Wokwi: Request a new License`（个人/开源 30 天，可续；商业按 Wokwi 条款；VS Code 不受 CI 50 分钟配额限制）。
2. 打开 `tools/hardware_lab/wokwi_vscode/`，首次运行 `./build.sh`。
3. F1 → `Wokwi: Start Simulator`；**保持模拟器标签页可见**。
4. 两条数据路径任选：
   - **固件直连（方案 B，推荐）**：`secrets.h` 存在时固件自己连 `ws://175.24.165.179:8080/mqtt`，串口会出现 `# direct MQTT connected`，不需要 bridge。见 `wokwi_vscode/README.md`。
   - **串口桥**：`secrets.h` 不存在时只输出 `SBJSON`，另一个终端跑
     ```bash
     ./tools/hardware_lab/scripts/lab.sh bridge \
       --device-id wokwi-dock-01 --model desk-dock-s3 \
       --source serial:rfc2217://localhost:4000 --idle-timeout 60 --hold
     ```
5. App 绑定 `wokwi-dock-01`；串口实时，不是日志回放。

### 为什么用 WebSocket 而不是 1883

Wokwi 虚拟 WiFi 免费（`Wokwi-GUEST`，空密码、信道 6），出网走公共 IoT Gateway：**只允许出站、不支持 ICMP，TCP/UDP 都放行**。腾讯云安全组只开了 8080（1883 公网不通），所以固件用 `ws://<host>:8080/mqtt`（ESP32 Arduino core 内置 esp-mqtt 原生支持 `ws://` URI 和 `mqtt` 子协议）。连本机/局域网入站才需要付费 Private Gateway，本方案不需要。

### 摄像头为什么不支持

Wokwi 官方 supported-hardware 里没有 ESP32-CAM 板、没有任何 camera part（OV2640/OV7670），ESP32-S3 的 I2S 明确标 ❌（"Not implemented"），LCD_CAM 根本没有条目；社区只能自己写 custom chip 假装相机。这与是否付费无关——Private Gateway 只解决联网，不增加外设。摄像头链路用 `tools/posture_lab`（Mac 摄像头）验证算法，真板再用 OV2640。

CLI 兜底（受 Wokwi CI 5 分钟/月度配额）：

```bash
export WOKWI_CLI_TOKEN=...   # 只放环境变量，不提交
./tools/hardware_lab/wokwi_vscode/run_cli.sh
```

`wokwi_vscode/README.md` 有完整配置和排障。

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

- 网页不能直连本机 MQTT；日志回放是快照/延迟链路，不是实时设备。**且网页项目文件是公开的**，不要往里加真实 `secrets.h`；直连走 VS Code / 真板。
- 主路径是 Wokwi 网页/VS Code；CLI 仅短时兜底，token/配额不提交。免费/付费功能以 Wokwi docs 为准。
- Wokwi 没有 ADS1115 官方 part：TDS/浊度用 ESP32 ADC + 电位器模拟；真板走 ADS1115。
- Wokwi 不做 OTA、命令/提醒回执；直连固件会立即回 `ota_unsupported` / `unsupported_command`，完整状态机用 `sb-sim run` 验证。
- OV2640/摄像头/音频不在 Wokwi 范围（连付费也不解锁）；用 `tools/posture_lab` 或真板。
- 公共网关只出站、无 ICMP；暴露本机端口/入站需付费 Private Gateway。

## 相关

- [`README.md`](README.md) 能力矩阵
- [`wiring.md`](wiring.md) 真实 S3 接线
- [`real-hardware-guide.md`](real-hardware-guide.md) 上板指南
