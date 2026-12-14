from __future__ import annotations

import argparse
import hashlib
import json
import os
import random
import signal
import sys
import threading
import time
import uuid
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import urlparse, urlunparse

import httpx
import paho.mqtt.client as mqtt

from .bridge import run_bridge
from .profiles import (
    TOPIC_PREFIX,
    Telemetry,
    build_heartbeat,
    build_hello,
    build_lab_telemetry,
    build_status,
    get_profile,
)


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
        self.profile = get_profile(args.model)
        self.name = args.name or self.profile.default_name
        self.telemetry = Telemetry(
            weight_g=args.weight_g,
            calibration_error_g=args.calibration_error_g,
            water_temp_c=args.water_temp_c,
            tds_ppm=args.tds_ppm,
            turbidity_ntu=args.turbidity_ntu,
            battery_pct=args.battery_pct,
        )
        self.firmware = args.firmware
        self.stop_event = threading.Event()
        self.announced = False
        self.connected = False
        self.seen_tasks: set[tuple[str, int]] = set()
        self.started_at = time.monotonic()
        self.settings: dict = {
            "demo_mode": False,
            "muted": False,
            "volume": 60,
            "drink_reminder_minutes": 60,
        }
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
        return build_status(
            device_id=self.device_id,
            profile=self.profile,
            firmware=self.firmware,
            online=online,
            ip="127.0.0.1",
            ssid="sim-wifi",
            rssi_dbm=-52,
            uptime_s=self._uptime(),
            reason=None if online else "shutdown",
        )

    def _heartbeat_payload(self) -> dict:
        return build_heartbeat(
            device_id=self.device_id,
            profile=self.profile,
            firmware=self.firmware,
            telemetry=self.telemetry,
            rssi_dbm=-52,
            uptime_s=self._uptime(),
            free_heap_bytes=142336,
            ip="127.0.0.1",
            ssid="sim-wifi",
        )

    def _lab_payload(self) -> dict:
        return build_lab_telemetry(
            device_id=self.device_id,
            profile=self.profile,
            telemetry=self.telemetry,
        )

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
        client.subscribe(self.topic("command"), qos=1)
        client.subscribe(self.topic("settings"), qos=1)
        client.subscribe(self.topic("reminder/command"), qos=1)

    def _on_subscribe(self, client, userdata, mid, reason_codes, properties) -> None:
        if self.announced:
            return
        self.announced = True
        self.publish(
            "hello",
            build_hello(
                device_id=self.device_id,
                profile=self.profile,
                firmware=self.firmware,
                name=self.name,
                mac="aa:bb:cc:dd:ee:ff",
            ),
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
        topic = str(message.topic)
        try:
            data = json.loads(message.payload.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            return
        if not isinstance(data, dict):
            return
        if topic == self.topic("ota/command"):
            if data.get("type") != "ota":
                return
            thread = threading.Thread(target=self._handle_ota, args=(data,), daemon=True)
            thread.start()
        elif topic == self.topic("command"):
            thread = threading.Thread(
                target=self._handle_command, args=(data,), daemon=True
            )
            thread.start()
        elif topic == self.topic("reminder/command"):
            thread = threading.Thread(
                target=self._handle_reminder_command, args=(data,), daemon=True
            )
            thread.start()
        elif topic == self.topic("settings"):
            payload = data.get("settings")
            if isinstance(payload, dict):
                self.settings.update(payload)
            print(f"[sim] settings updated: {self.settings}", flush=True)

    def _handle_command(self, command: dict) -> None:
        request_id = str(command.get("request_id") or "")
        kind = str(command.get("type") or "")
        if not request_id:
            return
        time.sleep(max(0.0, self.args.command_delay))
        if kind == "measure_water":
            ppm = max(0, min(5000, self.telemetry.tds_ppm + random.randint(-6, 6)))
            temp = round(self.telemetry.water_temp_c + random.uniform(-0.4, 0.4), 1)
            turbidity = round(
                max(0.0, self.telemetry.turbidity_ntu + random.uniform(-0.1, 0.1)), 2
            )
            self.telemetry.tds_ppm = ppm
            self.telemetry.water_temp_c = temp
            self.telemetry.turbidity_ntu = turbidity
            data = {
                "ppm": ppm,
                "water_temp_c": temp,
                "turbidity_ntu": turbidity,
            }
        elif kind == "posture_check":
            if random.random() < 0.12:
                data = {"result": "none"}
            else:
                upright = random.random() < 0.6
                data = {
                    "result": "upright" if upright else "slouch",
                    "score": random.randint(78, 95)
                    if upright
                    else random.randint(45, 65),
                    "confidence": round(random.uniform(0.85, 0.98), 2),
                }
        else:
            self.publish(
                "command/result",
                {
                    "v": 1,
                    "device_id": self.device_id,
                    "request_id": request_id,
                    "type": kind,
                    "ok": False,
                    "error": "unsupported_command",
                    "ts": iso_now(),
                },
            )
            return
        self.publish(
            "command/result",
            {
                "v": 1,
                "device_id": self.device_id,
                "request_id": request_id,
                "type": kind,
                "ok": True,
                "data": data,
                "ts": iso_now(),
            },
        )
        if kind == "measure_water":
            self.publish("heartbeat", self._heartbeat_payload())

    def _handle_reminder_command(self, command: dict) -> None:
        request_id = str(command.get("request_id") or "")
        scene = str(command.get("scene") or "drink")
        voice_id = command.get("voice_id")
        if not request_id:
            return
        if self.settings.get("muted"):
            action = "skipped"
            reason = "muted"
        else:
            action = "spoken"
            reason = None
            time.sleep(0.8)
        self.publish(
            "reminder",
            {
                "v": 1,
                "device_id": self.device_id,
                "event_id": str(uuid.uuid4()),
                "request_id": request_id,
                "scene": scene,
                "action": action,
                "voice_id": voice_id,
                "reason": reason,
                "ts": iso_now(),
            },
        )
        print(f"[sim] reminder {scene} -> {action}", flush=True)

    def _publish_drink_event(self) -> None:
        if self.profile.has_weight and self.telemetry.weight_g < 120:
            kind = "refill"
        else:
            kind = random.choices(
                ["drank", "missed", "refill", "away"],
                weights=[70, 10, 10, 10],
            )[0]
        amount_ml = 0
        away_minutes = 0
        if kind == "drank":
            amount_ml = random.randint(80, 160)
            self.telemetry.weight_g = max(0, self.telemetry.weight_g - amount_ml)
        elif kind == "refill":
            amount_ml = random.randint(100, 250)
            if self.profile.has_weight:
                self.telemetry.weight_g += amount_ml
        elif kind == "away":
            away_minutes = random.randint(10, 40)
        self.publish(
            "drink",
            {
                "v": 1,
                "device_id": self.device_id,
                "event_id": str(uuid.uuid4()),
                "kind": kind,
                "amount_ml": amount_ml,
                "away_minutes": away_minutes,
                "ts": iso_now(),
            },
        )

    def _publish_posture_event(self) -> None:
        upright = random.random() < 0.65
        self.publish(
            "posture",
            {
                "v": 1,
                "device_id": self.device_id,
                "record_id": str(uuid.uuid4()),
                "kind": "upright" if upright else "slouch",
                "score": random.randint(80, 96) if upright else random.randint(45, 65),
                "confidence": round(random.uniform(0.85, 0.98), 2),
                "ts": iso_now(),
            },
        )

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
            last_lab = 0.0
            last_drink = 0.0
            last_posture = 0.0
            while not self.stop_event.is_set():
                if self.connected:
                    self.publish("heartbeat", self._heartbeat_payload())
                    wants_lab = self.args.lab_telemetry == "all" or (
                        self.args.lab_telemetry == "water" and self.profile.has_water
                    )
                    if (
                        wants_lab
                        and time.monotonic() - last_lab >= self.args.lab_interval
                    ):
                        self.publish("lab/telemetry", self._lab_payload())
                        last_lab = time.monotonic()
                    if self.args.demo_events:
                        if time.monotonic() - last_drink >= self.args.drink_interval:
                            self._publish_drink_event()
                            last_drink = time.monotonic()
                        if (
                            time.monotonic() - last_posture
                            >= self.args.posture_interval
                        ):
                            self._publish_posture_event()
                            last_posture = time.monotonic()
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
    run.add_argument("--name", default=None, help="hello.name 覆盖值")
    run.add_argument("--weight-g", type=int, default=412)
    run.add_argument("--calibration-error-g", type=float, default=1.2)
    run.add_argument("--water-temp-c", type=float, default=25.0)
    run.add_argument("--tds-ppm", type=int, default=138)
    run.add_argument("--turbidity-ntu", type=float, default=0.8)
    run.add_argument("--battery-pct", type=int, default=86)
    run.add_argument(
        "--lab-telemetry",
        choices=["none", "water", "all"],
        default="none",
        help="额外发布 .../lab/telemetry（后端不入库，仅供实验室观察）",
    )
    run.add_argument("--lab-interval", type=float, default=5.0)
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
    run.add_argument(
        "--demo-events",
        action="store_true",
        help="周期性发布喝水/坐姿业务事件，便于 App/管理端联调",
    )
    run.add_argument("--drink-interval", type=float, default=30.0)
    run.add_argument("--posture-interval", type=float, default=60.0)
    run.add_argument(
        "--command-delay",
        type=float,
        default=1.5,
        help="收到 measure_water/posture_check 后延迟多少秒回结果",
    )

    bridge = sub.add_parser(
        "bridge", help="把串口/文件/Wokwi JSON lines 转成 MQTT 设备"
    )
    bridge.add_argument("--device-id", required=True)
    bridge.add_argument("--model", default="desk-dock-s3")
    bridge.add_argument("--name", default=None)
    bridge.add_argument("--firmware", default="0.1.0")
    bridge.add_argument(
        "--source",
        default="stdin",
        help="stdin | file:/path/to/serial.log | serial:/dev/cu.usbmodemXXX",
    )
    bridge.add_argument(
        "--format",
        choices=["sbjson", "posture-events"],
        default="sbjson",
        help="sbjson：模拟器/Wokwi 串口 JSON；posture-events：posture_lab 事件 JSONL",
    )
    bridge.add_argument("--baud", type=int, default=115200)
    bridge.add_argument("--follow", action="store_true", help="file 源持续 tail")
    bridge.add_argument("--replay-delay-ms", type=int, default=0)
    bridge.add_argument(
        "--idle-timeout",
        type=float,
        default=60.0,
        help="serial 源超过 N 秒无数据主动下线；0 关闭（默认 60）",
    )
    bridge.add_argument("--hold", action="store_true", help="输入结束后保持在线")
    bridge.add_argument("--once", action="store_true", help="只回放一遍，不进入 hold")
    bridge.add_argument("--jsonl", default=None, help="把归一化消息追加到 JSONL")
    bridge.add_argument("--dry-run", action="store_true", help="只打印 topic/payload，不连 MQTT")
    bridge.add_argument(
        "--ota-policy",
        choices=["reject", "ignore"],
        default="reject",
        help="bridge 不实现 OTA：默认快速回报 ota_unsupported",
    )
    bridge.add_argument(
        "--command-policy",
        choices=["synthesize", "ignore"],
        default="synthesize",
        help="收到 measure_water/posture_check 时合成结果或忽略",
    )
    bridge.add_argument(
        "--audio-url",
        default="",
        help="真板音频端点基址（如 http://192.168.2.174）；设置后提醒命令先播报再回执",
    )
    bridge.add_argument(
        "--weight-url",
        default="",
        help="真板 HX711 端点基址（如 http://192.168.2.174:81）；设置后轮询 /weight 并写入心跳",
    )
    bridge.add_argument(
        "--weight-interval",
        type=float,
        default=5.0,
        help="重量轮询间隔秒（默认 5）",
    )
    bridge.add_argument(
        "--tds-url",
        default="",
        help="真板 TDS 端点基址（如 http://192.168.2.174:81）；设置后轮询 /tds 并按 25°C 换算 tds_ppm",
    )
    bridge.add_argument(
        "--tds-interval",
        type=float,
        default=5.0,
        help="TDS 轮询间隔秒（默认 5）",
    )
    bridge.add_argument(
        "--calibration-error-g",
        type=float,
        default=None,
        help="覆盖 heartbeat 的 calibration_error_g；真板可设实测重复性误差",
    )
    bridge.add_argument(
        "--no-water",
        action="store_true",
        help="不发送任何水质字段；接真板 TDS 时不要带（与 --tds-url 互斥）",
    )
    bridge.add_argument(
        "--drink-detect",
        action="store_true",
        help="用重量采样做喝水判定（需 --weight-url）：端起放回后差值达到 --drink-trigger-g 记一次",
    )
    bridge.add_argument(
        "--drink-on-scale",
        action="store_true",
        help=(
            "秤上直接增减重量也记 drank/refill，不要求端起；适合不端起直接喝/倒。"
            "注意加减砝码也会被当成水"
        ),
    )
    bridge.add_argument(
        "--drink-min-weight-g",
        type=float,
        default=10.0,
        help="端起判定阈值（默认 10 g；只用于默认的端起/放回模式，--drink-on-scale 不适用）",
    )
    bridge.add_argument(
        "--drink-trigger-g",
        type=float,
        default=15.0,
        help="判定一次喝水的最小重量差（默认 15 g）",
    )
    bridge.add_argument(
        "--drink-tolerance-g",
        type=float,
        default=5.0,
        help="重量稳定判定的容差（默认 ±5 g）",
    )
    bridge.add_argument(
        "--drink-stable-seconds",
        type=float,
        default=3.0,
        help="放回后需要稳定多少秒才结算（默认 3 s）",
    )
    bridge.add_argument(
        "--drink-away-minutes",
        type=float,
        default=20.0,
        help="拿起超过 N 分钟记 away 并重置基线（默认 20 min）",
    )
    bridge.add_argument(
        "--audio-timeout",
        type=float,
        default=15.0,
        help="提醒音频 HTTP 超时秒数（默认 15，需覆盖整段语音播放）",
    )
    bridge.add_argument(
        "--tts",
        action="store_true",
        help="用 macOS say 合成提醒语音，经临时 HTTP 服务器喂给真板 /playurl",
    )
    bridge.add_argument(
        "--tts-voice",
        default="Tingting",
        help="say 语音名（默认 Tingting；Flo/Eddy 念中文会截断）",
    )
    bridge.add_argument(
        "--tts-drink-text",
        default="该喝水啦，起来喝口水吧。",
        help="喝水提醒的 TTS 文本",
    )
    bridge.add_argument(
        "--tts-posture-text",
        default="坐直一点，别驼背。",
        help="坐姿提醒的 TTS 文本",
    )
    bridge.add_argument(
        "--audio-clip-dir",
        default="",
        help="预置语音目录（读取 <scene>.wav，16-bit PCM）；优先于 --tts",
    )
    bridge.add_argument(
        "--audio-serve-host",
        default="",
        help="bridge 音频服务器的对外地址；默认按板子地址自动探测本机 LAN IP",
    )
    bridge.add_argument(
        "--snapshot-url",
        default="",
        help=(
            "后端地址（如 http://127.0.0.1:8080）：posture-events 收到带截图的轮次时"
            "把画面传到 /api/v1/app/posture/snapshot"
        ),
    )
    bridge.add_argument(
        "--tds-air-mv",
        type=float,
        default=2800.0,
        help=(
            "TDS 探头判定阈值（mV）：高于它视为没在水中（空气读数会饱和到约 3.8V），"
            "暂停检测、只保留最近一次数据"
        ),
    )
    bridge.add_argument(
        "--check-trigger-file",
        default="",
        help=(
            "posture_lab 的抽查触发文件：抽查时写入它，让 posture_lab 立刻抓拍一轮再回结果"
        ),
    )
    bridge.add_argument("--check-timeout", type=float, default=8.0)
    bridge.add_argument(
        "--slouch-remind",
        action="store_true",
        help="posture-events 收到 slouch 立即播报 posture 语音（本地联动，需 --audio-url）",
    )
    bridge.add_argument(
        "--slouch-cooldown",
        type=float,
        default=15.0,
        help="两次 slouch 播报的最小间隔秒数（默认 15）",
    )
    bridge.add_argument(
        "--presence",
        action=argparse.BooleanOptionalAction,
        default=None,
        help="是否发布 status/hello（posture 模式默认关闭）",
    )
    bridge.add_argument(
        "--synthesize-hello",
        action=argparse.BooleanOptionalAction,
        default=None,
        help="连接后是否合成 hello（posture 模式默认关闭）",
    )
    bridge.add_argument("--heartbeat-interval", type=float, default=30.0)
    bridge.add_argument(
        "--demo-posture-interval",
        type=float,
        default=0.0,
        help="周期性合成 posture 记录（Wokwi 无摄像头时用于演示）",
    )
    bridge.add_argument("--mqtt-host", default=os.getenv("MQTT_HOST", "127.0.0.1"))
    bridge.add_argument("--mqtt-port", type=int, default=int(os.getenv("MQTT_PORT", "1883")))
    bridge.add_argument("--mqtt-username", default=os.getenv("MQTT_DEVICE_USER", "device"))
    bridge.add_argument(
        "--mqtt-password-env",
        default="MQTT_DEVICE_PASSWORD",
        help="从该环境变量读取 MQTT 密码（默认 MQTT_DEVICE_PASSWORD）",
    )
    bridge.add_argument(
        "--mqtt-transport",
        choices=["tcp", "websockets"],
        default="tcp",
        help="MQTT 传输：tcp（1883）或 websockets（网关 /mqtt）",
    )
    bridge.add_argument("--mqtt-ws-path", default="/mqtt")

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
    if args.command == "bridge":
        run_bridge(args)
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
