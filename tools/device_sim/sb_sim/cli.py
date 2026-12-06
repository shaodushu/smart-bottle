from __future__ import annotations

import argparse
import hashlib
import json
import os
import signal
import sys
import threading
import time
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import urlparse, urlunparse

import httpx
import paho.mqtt.client as mqtt

TOPIC_PREFIX = "smartbottle/v1/devices"


def iso_now() -> str:
    return datetime.now(UTC).isoformat()


def make_firmware_bytes(version: str, size: int = 8192) -> bytes:
    header = b"\xe9ESP32-SIM\x00" + version.encode("ascii", errors="ignore")
    if size <= len(header):
        raise SystemExit("镜像大小太小")
    return header + b"\x00" * (size - len(header))


class Simulator:
    def __init__(self, args: argparse.Namespace) -> None:
        self.args = args
        self.device_id = args.device_id
        self.model = args.model
        self.firmware = args.firmware
        self.stop_event = threading.Event()
        self.announced = False
        self.connected = False
        self.seen_tasks: set[tuple[str, int]] = set()
        self.started_at = time.monotonic()
        self.password = os.environ.get(args.mqtt_password_env, "")
        if not self.password:
            raise SystemExit(
                f"缺少 MQTT 密码：请设置环境变量 {args.mqtt_password_env} 或 --mqtt-password-env"
            )
        self.client = mqtt.Client(
            callback_api_version=mqtt.CallbackAPIVersion.VERSION2,
            client_id=self.device_id,
            protocol=mqtt.MQTTv311,
            clean_session=True,
            transport=args.mqtt_transport,
        )
        if args.mqtt_transport == "websockets":
            self.client.ws_set_options(path=args.mqtt_ws_path)
        self.client.username_pw_set(args.mqtt_username, self.password)
        self.client.will_set(
            self.topic("status"),
            json.dumps(
                {"v": 1, "device_id": self.device_id, "online": False, "reason": "lwt"}
            ),
            qos=1,
            retain=True,
        )
        self.client.on_connect = self._on_connect
        self.client.on_subscribe = self._on_subscribe
        self.client.on_message = self._on_message
        self.client.on_disconnect = self._on_disconnect

    def topic(self, suffix: str) -> str:
        return f"{TOPIC_PREFIX}/{self.device_id}/{suffix}"

    def _uptime(self) -> int:
        return int(time.monotonic() - self.started_at)

    def _status_payload(self, online: bool = True) -> dict:
        payload = {
            "v": 1,
            "device_id": self.device_id,
            "online": online,
            "model": self.model,
            "fw_version": self.firmware,
            "ip": "127.0.0.1",
            "ssid": "sim-wifi",
            "rssi_dbm": -52,
            "uptime_s": self._uptime(),
            "ts": iso_now(),
        }
        if not online:
            payload["reason"] = "shutdown"
        return payload

    def _heartbeat_payload(self) -> dict:
        return {
            "v": 1,
            "device_id": self.device_id,
            "model": self.model,
            "fw_version": self.firmware,
            "rssi_dbm": -52,
            "uptime_s": self._uptime(),
            "free_heap_bytes": 142336,
            "ip": "127.0.0.1",
            "ssid": "sim-wifi",
            "weight_g": 412,
            "calibration_error_g": 1.2,
            "ts": iso_now(),
        }

    def publish(
        self,
        suffix: str,
        payload: dict,
        *,
        retain: bool = False,
        wait: bool = False,
    ) -> None:
        if not self.connected:
            return
        try:
            info = self.client.publish(
                self.topic(suffix),
                json.dumps(payload, ensure_ascii=False),
                qos=1,
                retain=retain,
            )
            if wait:
                info.wait_for_publish(timeout=5)
        except (ValueError, RuntimeError) as exc:
            print(f"[sim] publish {suffix} failed: {exc}", flush=True)

    def _on_connect(self, client, userdata, flags, reason_code, properties) -> None:
        if reason_code.is_failure:
            print(f"[sim] connect failed: {reason_code}", flush=True)
            return
        self.connected = True
        print(f"[sim] connected to {self.args.mqtt_host}:{self.args.mqtt_port}", flush=True)
        client.subscribe(self.topic("ota/command"), qos=1)

    def _on_subscribe(self, client, userdata, mid, reason_codes, properties) -> None:
        if self.announced:
            return
        self.announced = True
        self.publish(
            "hello",
            {
                "v": 1,
                "device_id": self.device_id,
                "model": self.model,
                "fw_version": self.firmware,
                "chip": "esp32s3",
                "mac": "aa:bb:cc:dd:ee:ff",
                "name": f"模拟基座 {self.device_id}",
                "ts": iso_now(),
            },
        )
        self.publish("status", self._status_payload(True), retain=True)
        self.publish(
            "ota/check",
            {
                "v": 1,
                "device_id": self.device_id,
                "current_version": self.firmware,
                "request_id": f"boot-{int(time.time())}",
            },
        )
        self.publish("heartbeat", self._heartbeat_payload())

    def _on_disconnect(self, client, userdata, disconnect_flags, reason_code, properties) -> None:
        self.connected = False
        print(f"[sim] disconnected: {reason_code}", flush=True)

    def _on_message(self, client, userdata, message) -> None:
        if message.topic != self.topic("ota/command"):
            return
        try:
            data = json.loads(message.payload.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            return
        if not isinstance(data, dict) or data.get("type") != "ota":
            return
        thread = threading.Thread(target=self._handle_ota, args=(data,), daemon=True)
        thread.start()

    def _report_progress(
        self, task_id: str, attempt: int, state: str, progress: int
    ) -> None:
        self.publish(
            "ota/progress",
            {
                "v": 1,
                "device_id": self.device_id,
                "task_id": task_id,
                "attempt": attempt,
                "state": state,
                "progress": progress,
                "ts": iso_now(),
            },
        )

    def _report_result(
        self,
        task_id: str,
        attempt: int,
        state: str,
        *,
        error_code: str | None = None,
        error_message: str | None = None,
        to_version: str | None = None,
    ) -> None:
        self.publish(
            "ota/result",
            {
                "v": 1,
                "device_id": self.device_id,
                "task_id": task_id,
                "attempt": attempt,
                "state": state,
                "from_version": self.firmware,
                "to_version": to_version,
                "error_code": error_code,
                "error_message": error_message,
                "ts": iso_now(),
            },
        )

    def _download_url(self, url: str) -> str:
        base = self.args.download_base_url
        if not base:
            return url
        parsed = urlparse(url)
        replacement = urlparse(base)
        return urlunparse(
            (
                replacement.scheme,
                replacement.netloc,
                parsed.path,
                parsed.params,
                parsed.query,
                parsed.fragment,
            )
        )

    def _handle_ota(self, command: dict) -> None:
        firmware = command.get("firmware") or {}
        task_id = str(command.get("task_id") or "")
        attempt = int(command.get("attempt") or 1)
        key = (task_id, attempt)
        if not task_id or key in self.seen_tasks:
            return
        self.seen_tasks.add(key)

        if firmware.get("model") != self.model:
            self._report_result(
                task_id,
                attempt,
                "failed",
                error_code="model_mismatch",
                error_message=f"设备型号 {self.model} 与固件型号 {firmware.get('model')} 不符",
            )
            return

        if self.args.ota_fail_mode == "http":
            self._report_result(
                task_id, attempt, "failed", error_code="download_error", error_message="模拟下载失败"
            )
            return
        if self.args.ota_fail_mode == "timeout":
            print("[sim] simulating timeout (no reports)", flush=True)
            return

        url = self._download_url(str(firmware.get("url") or ""))
        expected_sha = str(firmware.get("sha256") or "")
        expected_size = int(firmware.get("size_bytes") or 0)
        print(f"[sim] downloading {firmware.get('version')} from {url}", flush=True)

        digest = hashlib.sha256()
        downloaded = 0
        next_report = 0
        try:
            with httpx.stream("GET", url, timeout=60.0, follow_redirects=True) as response:
                response.raise_for_status()
                total = int(response.headers.get("content-length") or expected_size or 1)
                for chunk in response.iter_bytes(64 * 1024):
                    digest.update(chunk)
                    downloaded += len(chunk)
                    percent = min(99, int(downloaded * 100 / total))
                    if percent >= next_report:
                        self._report_progress(task_id, attempt, "downloading", percent)
                        next_report = percent + 10
                    if self.args.download_delay_ms:
                        time.sleep(self.args.download_delay_ms / 1000.0)
        except Exception as exc:  # noqa: BLE001
            self._report_result(
                task_id,
                attempt,
                "failed",
                error_code="download_error",
                error_message=str(exc)[:512],
            )
            return

        actual_sha = digest.hexdigest()
        self._report_progress(task_id, attempt, "verifying", 100)
        if self.args.ota_fail_mode == "sha256" or actual_sha != expected_sha:
            self._report_result(
                task_id,
                attempt,
                "failed",
                error_code="sha256_mismatch",
                error_message="固件 SHA-256 校验失败",
            )
            return

        self._report_progress(task_id, attempt, "applying", 100)
        time.sleep(1.0)
        target_version = str(firmware.get("version") or self.firmware)
        self.firmware = target_version
        self._report_result(task_id, attempt, "success", to_version=target_version)
        self.publish("status", self._status_payload(True), retain=True)
        self.publish("heartbeat", self._heartbeat_payload())
        print(f"[sim] upgraded to {target_version}", flush=True)
        if self.args.exit_after_upgrade:
            self.stop_event.set()

    def run(self) -> int:
        self.client.connect(
            self.args.mqtt_host,
            self.args.mqtt_port,
            keepalive=15,
        )
        self.client.loop_start()
        print(
            f"[sim] device={self.device_id} model={self.model} firmware={self.firmware}",
            flush=True,
        )
        try:
            while not self.stop_event.is_set():
                if self.connected:
                    self.publish("heartbeat", self._heartbeat_payload())
                self.stop_event.wait(self.args.heartbeat_interval)
        except KeyboardInterrupt:
            pass
        finally:
            if self.connected:
                self.publish("status", self._status_payload(False), retain=True, wait=True)
            self.client.disconnect()
            self.client.loop_stop()
        return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="sb-sim", description="智能水杯设备模拟器")
    sub = parser.add_subparsers(dest="command", required=True)

    run = sub.add_parser("run", help="模拟一台设备并接收 OTA")
    run.add_argument("--device-id", required=True)
    run.add_argument("--model", default="desk-dock-s3")
    run.add_argument("--firmware", default="1.0.0")
    run.add_argument("--mqtt-host", default=os.getenv("MQTT_HOST", "127.0.0.1"))
    run.add_argument("--mqtt-port", type=int, default=int(os.getenv("MQTT_PORT", "1883")))
    run.add_argument("--mqtt-username", default=os.getenv("MQTT_DEVICE_USER", "device"))
    run.add_argument(
        "--mqtt-password-env",
        default="MQTT_DEVICE_PASSWORD",
        help="从该环境变量读取 MQTT 密码（默认 MQTT_DEVICE_PASSWORD）",
    )
    run.add_argument(
        "--mqtt-transport",
        choices=["tcp", "websockets"],
        default="tcp",
        help="MQTT 传输：tcp（1883）或 websockets（网关 /mqtt）",
    )
    run.add_argument("--mqtt-ws-path", default="/mqtt")
    run.add_argument("--heartbeat-interval", type=float, default=30.0)
    run.add_argument(
        "--download-base-url",
        default=None,
        help="改写签名下载 URL 的 scheme/host，例如 http://127.0.0.1:8080",
    )
    run.add_argument(
        "--ota-fail-mode",
        choices=["none", "sha256", "http", "timeout"],
        default="none",
    )
    run.add_argument("--download-delay-ms", type=int, default=0)
    run.add_argument("--exit-after-upgrade", action="store_true")

    make = sub.add_parser("make-firmware", help="生成仅用于链路验证的假 ESP 镜像")
    make.add_argument("--version", required=True)
    make.add_argument("--model", default="desk-dock-s3")
    make.add_argument("--out", required=True)
    make.add_argument("--size", type=int, default=8192)

    sub.add_parser("info", help="打印 topic 模板")
    return parser


def main(argv: list[str] | None = None) -> None:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.command == "info":
        prefix = f"{TOPIC_PREFIX}/<device_id>"
        print(
            json.dumps(
                {
                    "prefix": prefix,
                    "topics": {
                        "status": f"{prefix}/status",
                        "heartbeat": f"{prefix}/heartbeat",
                        "hello": f"{prefix}/hello",
                        "ota_check": f"{prefix}/ota/check",
                        "ota_command": f"{prefix}/ota/command",
                        "ota_progress": f"{prefix}/ota/progress",
                        "ota_result": f"{prefix}/ota/result",
                    },
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return
    if args.command == "make-firmware":
        content = make_firmware_bytes(args.version, args.size)
        path = Path(args.out)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        print(
            json.dumps(
                {
                    "path": str(path),
                    "model": args.model,
                    "version": args.version,
                    "size_bytes": len(content),
                    "sha256": hashlib.sha256(content).hexdigest(),
                    "warning": "不可启动，仅用于模拟器/后台链路验证",
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return
    if args.command == "run":
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
        simulator = Simulator(args)
        sys.exit(simulator.run())


if __name__ == "__main__":
    main()
