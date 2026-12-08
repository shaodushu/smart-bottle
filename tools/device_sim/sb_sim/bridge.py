from __future__ import annotations

import json
import os
import random
import signal
import threading
import time
import uuid
from pathlib import Path

import paho.mqtt.client as mqtt

from .profiles import (
    TOPIC_PREFIX,
    Telemetry,
    build_heartbeat,
    build_hello,
    build_status,
    get_profile,
    iso_now,
)
from .protocol import (
    NormalizedMessage,
    normalize_posture_event,
    normalize_sbjson_line,
)
from .sources import read_lines


class Bridge:
    """Turn firmware/Wokwi serial JSON lines into an MQTT device.

    The bridge is a transport adapter, not a full virtual device:
    - forwards hello/status/heartbeat/ota progress/result to the standard topics
    - publishes sensor/posture frames to .../lab/telemetry or .../lab/posture
    - does not implement OTA; by default it rejects ota/command quickly so the
      backend task does not hang for 30 minutes. Use `sb-sim run` for OTA tests.
    """

    def __init__(self, args) -> None:
        self.args = args
        self.profile = get_profile(args.model)
        self.device_id = args.device_id
        self.name = args.name or self.profile.default_name
        self.firmware = args.firmware
        self.presence = (
            args.presence
            if args.presence is not None
            else args.format != "posture-events"
        )
        self.synthesize_hello = (
            args.synthesize_hello
            if args.synthesize_hello is not None
            else self.presence
        )
        self.password = os.environ.get(args.mqtt_password_env, "")
        if not args.dry_run and not self.password:
            raise SystemExit(
                f"缺少 MQTT 密码：请设置环境变量 {args.mqtt_password_env}"
            )

        self.connected = False
        self.presence_sent = False
        self.stop_event = threading.Event()
        self.started_at = time.monotonic()
        self.last_heartbeat_at = 0.0
        self.last_telemetry = Telemetry()
        self.last_posture: dict | None = None
        self.last_posture_at = 0.0
        self._last_line = ""
        self._last_line_at = 0.0
        self.settings: dict = {
            "demo_mode": False,
            "muted": False,
            "volume": 60,
        }
        self.client: mqtt.Client | None = None
        self.jsonl_path = Path(args.jsonl).expanduser() if args.jsonl else None
        if self.jsonl_path is not None:
            self.jsonl_path.parent.mkdir(parents=True, exist_ok=True)

        if not args.dry_run:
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
                    {
                        "v": 1,
                        "device_id": self.device_id,
                        "online": False,
                        "reason": "lwt",
                    }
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

    def publish(
        self,
        suffix: str,
        payload: dict,
        *,
        retain: bool = False,
        wait: bool = False,
    ) -> None:
        topic = self.topic(suffix)
        body = json.dumps(payload, ensure_ascii=False)
        if self.args.dry_run:
            print(f"[dry-run] {topic} {body}", flush=True)
            return
        if self.client is None or not self.connected:
            print(f"[bridge] MQTT 未连接，丢弃 {topic}", flush=True)
            return
        try:
            info = self.client.publish(topic, body, qos=1, retain=retain)
            if wait:
                info.wait_for_publish(timeout=5)
        except (ValueError, RuntimeError) as exc:
            print(f"[bridge] publish {suffix} failed: {exc}", flush=True)

    def _online_payload(self) -> dict:
        return build_status(
            device_id=self.device_id,
            profile=self.profile,
            firmware=self.firmware,
            online=True,
            ip="127.0.0.1",
            ssid="lab-bridge",
            rssi_dbm=-52,
            uptime_s=self._uptime(),
        )

    def _offline_payload(self) -> dict:
        return {
            "v": 1,
            "device_id": self.device_id,
            "online": False,
            "reason": "shutdown",
        }

    def _hello_payload(self) -> dict:
        return build_hello(
            device_id=self.device_id,
            profile=self.profile,
            firmware=self.firmware,
            name=self.name,
            mac="aa:bb:cc:dd:ee:01",
        )

    def _send_presence(self) -> None:
        if not self.presence or self.presence_sent:
            return
        self.publish("status", self._online_payload(), retain=True)
        if self.synthesize_hello:
            self.publish("hello", self._hello_payload())
        self.presence_sent = True

    def _on_connect(self, client, userdata, flags, reason_code, properties) -> None:
        if reason_code.is_failure:
            print(f"[bridge] connect failed: {reason_code}", flush=True)
            return
        self.connected = True
        print(
            f"[bridge] connected to {self.args.mqtt_host}:{self.args.mqtt_port}",
            flush=True,
        )
        client.subscribe(self.topic("ota/command"), qos=1)
        client.subscribe(self.topic("command"), qos=1)
        client.subscribe(self.topic("settings"), qos=1)
        client.subscribe(self.topic("reminder/command"), qos=1)

    def _on_subscribe(self, client, userdata, mid, reason_codes, properties) -> None:
        self._send_presence()

    def _on_disconnect(self, client, userdata, disconnect_flags, reason_code, properties) -> None:
        self.connected = False
        print(f"[bridge] disconnected: {reason_code}", flush=True)

    def _on_message(self, client, userdata, message) -> None:
        topic = str(message.topic)
        try:
            data = json.loads(message.payload.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            return
        if not isinstance(data, dict):
            return
        if topic == self.topic("ota/command"):
            self._handle_ota_command(data)
        elif topic == self.topic("command"):
            self._handle_device_command(data)
        elif topic == self.topic("settings"):
            settings = data.get("settings")
            if isinstance(settings, dict):
                self.settings.update(settings)
            print(f"[bridge] settings updated: {self.settings}", flush=True)
        elif topic == self.topic("reminder/command"):
            self._handle_reminder_command(data)

    def _handle_device_command(self, command: dict) -> None:
        request_id = str(command.get("request_id") or "")
        kind = str(command.get("type") or "")
        if not request_id:
            return
        if self.args.command_policy == "ignore":
            print(f"[bridge] command ignored: {kind}", flush=True)
            return
        if kind == "measure_water":
            data = {
                "ppm": int(self.last_telemetry.tds_ppm),
                "water_temp_c": round(float(self.last_telemetry.water_temp_c), 1),
                "turbidity_ntu": round(float(self.last_telemetry.turbidity_ntu), 2),
            }
        elif kind == "posture_check":
            if (
                self.last_posture is not None
                and time.monotonic() - self.last_posture_at <= 60
            ):
                data = {
                    "result": self.last_posture.get("kind"),
                    "score": self.last_posture.get("score", 0),
                    "confidence": self.last_posture.get("confidence", 0.0),
                }
            else:
                data = {"result": "none"}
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

    def _handle_reminder_command(self, command: dict) -> None:
        request_id = str(command.get("request_id") or "")
        if not request_id:
            return
        muted = bool(self.settings.get("muted"))
        self.publish(
            "reminder",
            {
                "v": 1,
                "device_id": self.device_id,
                "event_id": str(uuid.uuid4()),
                "request_id": request_id,
                "scene": command.get("scene") or "drink",
                "action": "skipped" if muted else "spoken",
                "voice_id": command.get("voice_id"),
                "reason": "muted" if muted else None,
                "ts": iso_now(),
            },
        )

    def _handle_ota_command(self, command: dict) -> None:
        task_id = str(command.get("task_id") or "")
        attempt = int(command.get("attempt") or 1)
        if not task_id:
            return
        if self.args.ota_policy == "ignore":
            print(f"[bridge] OTA command ignored: {task_id}", flush=True)
            return
        self.publish(
            "ota/result",
            {
                "v": 1,
                "device_id": self.device_id,
                "task_id": task_id,
                "attempt": attempt,
                "state": "failed",
                "error_code": "ota_unsupported",
                "error_message": "串口桥不实现 OTA；请用 sb-sim run 验证 OTA 链路",
                "ts": iso_now(),
            },
        )
        print(f"[bridge] OTA command rejected (bridge): {task_id}", flush=True)

    def _update_telemetry(self, readings: dict) -> None:
        def number(key: str, default):
            value = readings.get(key, default)
            try:
                return type(default)(value)
            except (TypeError, ValueError):
                return default

        self.last_telemetry = Telemetry(
            weight_g=number("weight_g", self.last_telemetry.weight_g),
            calibration_error_g=number(
                "calibration_error_g", self.last_telemetry.calibration_error_g
            ),
            water_temp_c=number("water_temp_c", self.last_telemetry.water_temp_c),
            tds_ppm=number("tds_ppm", self.last_telemetry.tds_ppm),
            turbidity_ntu=number("turbidity_ntu", self.last_telemetry.turbidity_ntu),
            battery_pct=number("battery_pct", self.last_telemetry.battery_pct),
        )

    def _write_jsonl(self, message: NormalizedMessage) -> None:
        if self.jsonl_path is None:
            return
        row = {
            "ts": iso_now(),
            "topic": self.topic(message.suffix),
            "payload": message.payload,
        }
        with self.jsonl_path.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(row, ensure_ascii=False) + "\n")

    def handle_line(self, line: str) -> None:
        # ESP32 sketches often write the same SBJSON line to both
        # Serial and Serial0; drop the immediate duplicate.
        stripped = line.strip()
        now = time.monotonic()
        if (
            stripped
            and stripped == self._last_line
            and now - self._last_line_at < 0.5
        ):
            return
        self._last_line = stripped
        self._last_line_at = now
        if self.args.format == "posture-events":
            message = normalize_posture_event(
                line, device_id=self.device_id, profile=self.profile
            )
        else:
            message = normalize_sbjson_line(
                line,
                device_id=self.device_id,
                profile=self.profile,
                default_name=self.name,
            )
        if message is None:
            return
        self._write_jsonl(message)
        self.publish(message.suffix, message.payload)
        if message.suffix == "hello":
            self.presence_sent = True
        elif message.suffix == "heartbeat":
            self.last_heartbeat_at = time.monotonic()
        elif message.suffix == "lab/telemetry":
            readings = message.payload.get("readings")
            if isinstance(readings, dict):
                self._update_telemetry(readings)
        elif message.suffix == "posture":
            self.last_posture = message.payload
            self.last_posture_at = time.monotonic()

    def _hold(self) -> None:
        print("[bridge] 输入结束，--hold 保持在线（Ctrl-C 退出）", flush=True)
        while not self.stop_event.is_set():
            if (
                self.presence
                and time.monotonic() - self.last_heartbeat_at
                >= self.args.heartbeat_interval
            ):
                self.publish(
                    "heartbeat",
                    build_heartbeat(
                        device_id=self.device_id,
                        profile=self.profile,
                        firmware=self.firmware,
                        telemetry=self.last_telemetry,
                        rssi_dbm=-52,
                        uptime_s=self._uptime(),
                        free_heap_bytes=142336,
                        ip="127.0.0.1",
                        ssid="lab-bridge",
                    ),
                )
                self.last_heartbeat_at = time.monotonic()
            self.stop_event.wait(1.0)

    def _posture_loop(self) -> None:
        interval = self.args.demo_posture_interval
        if interval <= 0:
            return
        while not self.stop_event.is_set():
            upright = random.random() < 0.65
            payload = {
                "v": 1,
                "device_id": self.device_id,
                "record_id": str(uuid.uuid4()),
                "kind": "upright" if upright else "slouch",
                "score": random.randint(80, 96)
                if upright
                else random.randint(45, 65),
                "confidence": round(random.uniform(0.85, 0.98), 2),
                "ts": iso_now(),
            }
            self.publish("posture", payload)
            self.last_posture = payload
            self.last_posture_at = time.monotonic()
            self.stop_event.wait(max(2.0, interval))

    def run(self) -> int:
        if not self.args.dry_run and self.client is not None:
            self.client.connect(
                self.args.mqtt_host,
                self.args.mqtt_port,
                keepalive=30,
            )
            self.client.loop_start()
            deadline = time.monotonic() + 10
            while not self.connected and time.monotonic() < deadline:
                time.sleep(0.1)
            if not self.connected:
                raise SystemExit("MQTT 连接超时")
            if self.args.demo_posture_interval > 0:
                threading.Thread(
                    target=self._posture_loop, daemon=True
                ).start()

        print(
            f"[bridge] device={self.device_id} model={self.profile.model} "
            f"format={self.args.format} presence={self.presence}",
            flush=True,
        )
        try:
            for line in read_lines(
                self.args.source,
                baud=self.args.baud,
                follow=self.args.follow,
                replay_delay_ms=self.args.replay_delay_ms,
                idle_timeout=self.args.idle_timeout,
            ):
                if self.stop_event.is_set():
                    break
                self.handle_line(line)
            if self.args.hold and not self.args.once:
                self._hold()
        except KeyboardInterrupt:
            pass
        finally:
            if self.client is not None and self.connected:
                if self.presence:
                    self.publish(
                        "status", self._offline_payload(), retain=True, wait=True
                    )
                self.client.disconnect()
                self.client.loop_stop()
            self.connected = False
        return 0


def run_bridge(args) -> None:
    bridge = Bridge(args)
    signal.signal(signal.SIGTERM, lambda *_: bridge.stop_event.set())
    raise SystemExit(bridge.run())
