# 设备模拟器 sb-sim

没有真实 ESP32 固件时，用这台模拟设备验证 MQTT 在线状态与 OTA 全链路。

## 安装

```bash
cd tools/device_sim
uv sync
```

## 生成测试固件

```bash
uv run sb-sim make-firmware --version 1.1.0 --model desk-dock-s3 --out /tmp/dummy-1.1.0.bin
```

生成的文件带 ESP magic `0xE9` 和版本头，**不可启动**，只用于后台/模拟器链路验证。管理后台上传这个文件即可。

## 运行

```bash
export MQTT_DEVICE_PASSWORD='与 deploy/.env 一致'
uv run sb-sim run \
  --device-id sim-dock-01 \
  --model desk-dock-s3 \
  --firmware 1.0.0 \
  --mqtt-host 127.0.0.1 --mqtt-port 1883 \
  --mqtt-username device \
  --heartbeat-interval 5 \
  --download-base-url http://127.0.0.1:8080
```

- 连接后先订阅 `ota/command`，再发布 retained online、hello、ota/check。
- 每 `--heartbeat-interval` 秒发心跳（版本/RSSI/uptime/重量）。
- 收到 OTA：下载签名 URL，边下边算 SHA-256，回报 下载中 → 校验中 → 写入中 → 成功，并更新本地版本。
- `--exit-after-upgrade`：成功后退出，便于脚本断言。
- `--download-base-url`：本机运行时改写签名 URL 的 host；容器内用 `http://backend:8080`。
- WebSocket 入口（1883 被安全组拦截时）：

```bash
uv run sb-sim run --device-id sim-ws-01 --model desk-dock-s3 --firmware 1.0.0 \
  --mqtt-host <PUBLIC_HOST> --mqtt-port 8080 --mqtt-transport websockets \
  --mqtt-ws-path /mqtt --mqtt-username device \
  --heartbeat-interval 5 --download-base-url http://<PUBLIC_HOST>:8080
```

## 故障与离线验证

- `--ota-fail-mode sha256`：下载完成但故意校验失败，后端应显示 failed；之后可重试。
- `--ota-fail-mode http`：直接模拟下载失败。
- `--ota-fail-mode timeout`：不回报，用于观察后端超时（默认 30min，较长）。
- 直接 `Ctrl-C`/`kill` 进程：broker 检测断线并发布 LWT，后台显示离线；重新启动即模拟设备重新上线并补发 pending 任务。
- 也可在后台先创建部署（设备离线），再启动模拟器验证补发。

## Topic

见 [docs/device-management/mqtt-contract.md](../../docs/device-management/mqtt-contract.md)。
