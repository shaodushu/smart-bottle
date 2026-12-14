from __future__ import annotations

import json
import math
import os
import random
import signal
import socket
import subprocess
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import uuid
from dataclasses import replace
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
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


def _local_ip_towards(host: str) -> str:
    """Best-effort local IP the board can use to reach this Mac."""
    if not host:
        return ""
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect((host, 9))  # no packet is sent for UDP connect
            return str(sock.getsockname()[0])
    except OSError:
        return ""


def tds_ppm_from_mv(mv: float, temp_c: float = 25.0) -> int:
    """Convert TDS AOUT millivolts to ppm with the DFRobot-style curve.

    This is the same formula used by the `bottle-base-s3`/`desk-dock-s3`
    sketches, with a 25 C reference. It is a trend estimate, not a calibrated
    absolute value (no standard solution has been used yet).
    """

    try:
        millivolts = float(mv)
        temperature = float(temp_c)
    except (TypeError, ValueError):
        return 0
    if not math.isfinite(millivolts) or millivolts <= 0:
        return 0
    if not math.isfinite(temperature):
        temperature = 25.0
    voltage = millivolts / 1000.0
    ec = (133.42 * voltage**3 - 255.86 * voltage**2 + 857.39 * voltage) * 0.5
    ec25 = ec / (1.0 + 0.02 * (temperature - 25.0))
    return max(0, min(5000, int(round(ec25 * 0.55))))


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
        self.no_water = bool(getattr(args, "no_water", False))
        if self.no_water:
            # The camera/HX711 board has no TDS/temperature sensors. Keep the
            # model identity but stop advertising the simulator's water fields.
            self.profile = replace(self.profile, has_water=False)
        # Optional real TDS hook: poll the board's ADS1115 endpoint and publish
        # only tds_ppm. `--no-water` must not silently suppress it.
        self.tds_url = (getattr(args, "tds_url", "") or "").rstrip("/")
        self.tds_interval = max(1.0, float(getattr(args, "tds_interval", 5.0)))
        if self.tds_url and self.no_water:
            raise SystemExit("--tds-url 与 --no-water 互斥：接真板 TDS 时去掉 --no-water")
        if self.tds_url:
            # Stay silent about water until the first successful sample; then
            # advertise only tds_ppm (no fake temperature/turbidity/battery).
            self.profile = replace(self.profile, has_water=False)
        self._tds_ok = False
        # TDS 探头是否浸在水中：空气中读数会饱和到接近供电电压（约 3.8 V），
        # 水里通常几百 mV ~ 1.x V。高于阈值就判定「没入水」，不进水质记录。
        self.tds_air_mv = float(getattr(args, "tds_air_mv", 2800.0))
        self._tds_in_water = False
        self._tds_last_ppm: int | None = None
        self._tds_last_at = ""
        self._tds_failures = 0
        self._last_logged_tds: int | None = None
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
        # Optional real-speaker hook (hardware lab): after a reminder command,
        # ask the board to play its scene prompt before acking `spoken`.
        self.audio_url = (getattr(args, "audio_url", "") or "").rstrip("/")
        self.snapshot_url = (getattr(args, "snapshot_url", "") or "").rstrip("/")
        _check_trigger = getattr(args, "check_trigger_file", "") or ""
        self.check_trigger_file = Path(_check_trigger) if _check_trigger else None
        self.check_timeout = float(getattr(args, "check_timeout", 8.0))
        self._check_id = ""
        self._check_result: dict | None = None
        self._check_done = threading.Event()
        self.audio_timeout = getattr(args, "audio_timeout", 15.0)
        self.tts = bool(getattr(args, "tts", False))
        self.tts_voice = getattr(args, "tts_voice", "Tingting")
        self.tts_texts = {
            "drink": getattr(args, "tts_drink_text", "该喝水啦，起来喝口水吧。"),
            "posture": getattr(args, "tts_posture_text", "坐直一点，别驼背。"),
        }
        clip_dir = getattr(args, "audio_clip_dir", "") or ""
        self.audio_clip_dir = Path(clip_dir).expanduser() if clip_dir else None
        self.audio_serve_host = getattr(args, "audio_serve_host", "") or ""
        self._audio_server: ThreadingHTTPServer | None = None
        self._audio_clips: dict[str, bytes] = {}
        self._tts_cache: dict[str, bytes] = {}
        self._audio_host = ""
        self._audio_port = 0
        # Hardware-lab demo hook: speak right after a slouch round arrives,
        # without waiting for the backend timer-based reminder.
        # Optional real load-cell hook (hardware lab): poll the board's HX711
        # endpoint and carry the latest grams in heartbeat/telemetry payloads.
        self.weight_url = (getattr(args, "weight_url", "") or "").rstrip("/")
        # Board LAN IP: derived from the hardware endpoints the bridge talks to
        # (the camera /jpg and audio endpoints live on the same ESP32-S3).
        self.board_ip = "127.0.0.1"
        _tds_url = (getattr(args, "tds_url", "") or "").rstrip("/")
        for _candidate in (self.weight_url, _tds_url, self.audio_url):
            if not _candidate:
                continue
            try:
                _host = urllib.parse.urlparse(_candidate).hostname or ""
            except ValueError:
                _host = ""
            if _host:
                self.board_ip = _host
                break
        self.weight_interval = max(1.0, float(getattr(args, "weight_interval", 5.0)))
        self.calibration_error_g = getattr(args, "calibration_error_g", None)
        self._weight_ok = False
        self._weight_failures = 0
        # Optional real drinking detector, driven by the same weight samples.
        self.drink_detect = bool(getattr(args, "drink_detect", False))
        if self.drink_detect and not self.weight_url:
            raise SystemExit("--drink-detect 需要同时设置 --weight-url")
        self.drink_min_weight = max(
            0.0, float(getattr(args, "drink_min_weight_g", 10.0))
        )
        self.drink_trigger = max(1.0, float(getattr(args, "drink_trigger_g", 15.0)))
        self.drink_tolerance = max(
            0.5, float(getattr(args, "drink_tolerance_g", 5.0))
        )
        self.drink_stable_seconds = max(
            0.0, float(getattr(args, "drink_stable_seconds", 3.0))
        )
        self.drink_away_minutes = max(
            1.0, float(getattr(args, "drink_away_minutes", 20.0))
        )
        # On-scale decreases are ambiguous: taking calibration weights off the
        # scale looks exactly like drinking. The default requires a real
        # lift/return; opt in when the bottle stays on the scale and every
        # stable delta should count as water (weights included).
        self.drink_on_scale = bool(getattr(args, "drink_on_scale", False))
        self._drink_state = "empty"
        self._drink_baseline: float | None = None
        self._drink_lifted_at: float | None = None
        self._drink_candidate: tuple[float, float] | None = None
        self.slouch_remind = bool(getattr(args, "slouch_remind", False))
        self.slouch_cooldown = float(getattr(args, "slouch_cooldown", 15.0))
        self._last_slouch_audio_at = float("-inf")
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
        self.last_telemetry.tds_configured = bool(self.tds_url)
        if self.weight_url:
            # Do not publish the simulator's demo 412 g before the first real
            # HX711 sample arrives.
            self.last_telemetry.weight_g = 0
        if self.calibration_error_g is not None:
            self.last_telemetry.calibration_error_g = float(self.calibration_error_g)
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
            threading.Thread(
                target=self._handle_device_command, args=(data,), daemon=True
            ).start()
        elif topic == self.topic("settings"):
            settings = data.get("settings")
            if isinstance(settings, dict):
                self.settings.update(settings)
            print(f"[bridge] settings updated: {self.settings}", flush=True)
        elif topic == self.topic("reminder/command"):
            # Playback can take ~1 s; keep the paho network loop responsive.
            threading.Thread(
                target=self._handle_reminder_command, args=(data,), daemon=True
            ).start()

    def _run_fresh_check(self, request_id: str) -> dict | None:
        """抽查：写触发文件让 posture_lab 立刻抓拍一轮，等结果（最多 check_timeout 秒）。"""
        if self.check_trigger_file is None:
            return None
        self._check_id = request_id
        self._check_result = None
        self._check_done = threading.Event()
        try:
            tmp = self.check_trigger_file.with_name(
                self.check_trigger_file.name + ".tmp"
            )
            tmp.write_text(request_id, encoding="utf-8")
            os.replace(tmp, self.check_trigger_file)
        except OSError as exc:
            print(f"[bridge] check trigger failed: {exc}", flush=True)
            return None
        if not self._check_done.wait(timeout=self.check_timeout):
            print("[bridge] check round timed out", flush=True)
            return None
        return self._check_result

    def _finish_check_if_match(
        self, raw_event: dict | None, payload: dict | None
    ) -> None:
        if not isinstance(raw_event, dict) or raw_event.get("type") != "round_captured":
            return
        check_id = str((raw_event.get("data") or {}).get("check_id") or "")
        if not check_id or check_id != self._check_id:
            return
        if payload is None:
            self._check_result = {"result": "none"}
        else:
            self._check_result = {
                "result": payload.get("kind"),
                "score": payload.get("score", 0),
                "confidence": payload.get("confidence", 0.0),
                "record_id": payload.get("record_id"),
            }
        self._check_done.set()

    def _handle_device_command(self, command: dict) -> None:
        request_id = str(command.get("request_id") or "")
        kind = str(command.get("type") or "")
        if not request_id:
            return
        if kind == "measure_water" and self.no_water:
            self.publish(
                "command/result",
                {
                    "v": 1,
                    "device_id": self.device_id,
                    "request_id": request_id,
                    "type": kind,
                    "ok": False,
                    "error": "water_sensor_unavailable",
                    "ts": iso_now(),
                },
            )
            return
        if kind == "measure_water" and self.tds_url and not self._tds_in_water:
            self.publish(
                "command/result",
                {
                    "v": 1,
                    "device_id": self.device_id,
                    "request_id": request_id,
                    "type": kind,
                    "ok": False,
                    "error": "tds_not_in_water",
                    "ts": iso_now(),
                },
            )
            return
        if kind == "measure_water" and self.tds_url and not self._tds_ok:
            self.publish(
                "command/result",
                {
                    "v": 1,
                    "device_id": self.device_id,
                    "request_id": request_id,
                    "type": kind,
                    "ok": False,
                    "error": "water_sensor_unavailable",
                    "ts": iso_now(),
                },
            )
            return
        if self.args.command_policy == "ignore":
            print(f"[bridge] command ignored: {kind}", flush=True)
            return
        if kind == "measure_water":
            if self.tds_url:
                data = {"ppm": int(self.last_telemetry.tds_ppm)}
            else:
                data = {
                    "ppm": int(self.last_telemetry.tds_ppm),
                    "water_temp_c": round(float(self.last_telemetry.water_temp_c), 1),
                    "turbidity_ntu": round(float(self.last_telemetry.turbidity_ntu), 2),
                }
        elif kind == "posture_check":
            # 抽查 = 让 posture_lab 立刻抓拍一轮（约 2 秒），用这一轮的新结果回包。
            data = self._run_fresh_check(request_id)
            if data is None:
                if (
                    self.last_posture is not None
                    and time.monotonic() - self.last_posture_at <= 60
                ):
                    data = {
                        "result": self.last_posture.get("kind"),
                        "score": self.last_posture.get("score", 0),
                        "confidence": self.last_posture.get("confidence", 0.0),
                        "record_id": self.last_posture.get("record_id"),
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

    def _synthesize_tts(self, scene: str) -> bytes:
        text = self.tts_texts.get(scene, self.tts_texts["drink"])
        with tempfile.TemporaryDirectory(prefix="sb-tts-") as tmp:
            aiff = Path(tmp) / "clip.aiff"
            wav = Path(tmp) / "clip.wav"
            subprocess.run(
                ["say", "-v", self.tts_voice, "-o", str(aiff), text],
                check=True,
                capture_output=True,
                timeout=20,
            )
            subprocess.run(
                [
                    "afconvert",
                    "-f",
                    "WAVE",
                    "-d",
                    "LEI16@16000",
                    "-c",
                    "1",
                    str(aiff),
                    str(wav),
                ],
                check=True,
                capture_output=True,
                timeout=20,
            )
            data = wav.read_bytes()
        if len(data) <= 44:
            raise RuntimeError(f"empty tts output for {scene}")
        print(
            f"[bridge] tts {scene} voice={self.tts_voice} bytes={len(data)}",
            flush=True,
        )
        return data

    def _resolve_audio(self, scene: str) -> bytes:
        if self.audio_clip_dir is not None:
            path = self.audio_clip_dir / f"{scene}.wav"
            if path.is_file():
                return path.read_bytes()
            print(f"[bridge] audio clip missing: {path}", flush=True)
        if self.tts:
            if scene not in self._tts_cache:
                try:
                    self._tts_cache[scene] = self._synthesize_tts(scene)
                except Exception as exc:  # noqa: BLE001 - fall back to tones
                    print(f"[bridge] tts failed: {exc}; using tones", flush=True)
                    return b""
            return self._tts_cache[scene]
        return b""

    def _ensure_audio_server(self) -> None:
        if self._audio_server is not None:
            return
        if not self._audio_host:
            board_host = urllib.parse.urlparse(self.audio_url).hostname or ""
            self._audio_host = self.audio_serve_host or _local_ip_towards(board_host)
            if not self._audio_host:
                raise RuntimeError(
                    "cannot determine local IP for audio; pass --audio-serve-host"
                )
        bridge = self

        class ClipHandler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:  # noqa: N802
                token = ""
                if self.path.startswith("/c/"):
                    token = self.path[len("/c/") :].split(".wav", 1)[0]
                data = bridge._audio_clips.get(token)
                if data is None:
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header("Content-Type", "audio/wav")
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(data)

            def log_message(self, *args) -> None:
                pass

        server = ThreadingHTTPServer(("0.0.0.0", 0), ClipHandler)
        server.daemon_threads = True
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self._audio_server = server
        self._audio_port = int(server.server_address[1])
        print(
            f"[bridge] audio server http://{self._audio_host}:{self._audio_port}/",
            flush=True,
        )

    def _serve_audio(self, data: bytes) -> str:
        self._ensure_audio_server()
        token = uuid.uuid4().hex
        self._audio_clips[token] = data
        if len(self._audio_clips) > 8:
            for old in list(self._audio_clips)[:-8]:
                self._audio_clips.pop(old, None)
        return f"http://{self._audio_host}:{self._audio_port}/c/{token}.wav"

    def _play_reminder_audio(self, scene: str, clip_url: str | None = None) -> None:
        volume = int(self.settings.get("volume", 60) or 60)
        volume = max(0, min(100, volume))
        audio = b""
        if clip_url:
            # 后台已把选中的语音存成 WAV：板子直接按 URL 拉取播放。
            kind = "wav(url)"
            query = urllib.parse.urlencode({"url": clip_url, "volume": volume})
            url = f"{self.audio_url}/playurl?{query}"
            with urllib.request.urlopen(url, timeout=self.audio_timeout) as response:
                body = response.read(256).decode("utf-8", "replace")
                if response.status != 200:
                    raise RuntimeError(f"HTTP {response.status}: {body}")
            print(f"[bridge] audio {scene} {kind} volume={volume} -> {body}", flush=True)
            return
        audio = self._resolve_audio(scene)
        if audio:
            clip_url = self._serve_audio(audio)
            url = f"{self.audio_url}/playurl?url={clip_url}&volume={volume}"
            kind = "wav"
        else:
            query = urllib.parse.urlencode({"scene": scene, "volume": volume})
            url = f"{self.audio_url}/play?{query}"
            kind = "tones"
        with urllib.request.urlopen(url, timeout=self.audio_timeout) as response:
            body = response.read(256).decode("utf-8", "replace")
            if response.status != 200:
                raise RuntimeError(f"HTTP {response.status}: {body}")
        print(f"[bridge] audio {scene} {kind} volume={volume} -> {body}", flush=True)

    def _slouch_due(self, payload: dict) -> bool:
        if not self.slouch_remind or not self.audio_url:
            return False
        if payload.get("kind") != "slouch":
            return False
        now = time.monotonic()
        if now - self._last_slouch_audio_at < self.slouch_cooldown:
            return False
        self._last_slouch_audio_at = now
        return True

    def _maybe_remind_slouch(self, payload: dict) -> None:
        if not self._slouch_due(payload):
            return

        def play() -> None:
            try:
                self._play_reminder_audio("posture")
                print(
                    f"[bridge] slouch -> spoken score={payload.get('score')}",
                    flush=True,
                )
            except Exception as exc:  # noqa: BLE001 - demo hook must not crash
                print(f"[bridge] slouch audio failed: {exc}", flush=True)

        threading.Thread(target=play, daemon=True).start()

    def _upload_posture_snapshot(self, path: str, payload: dict) -> None:
        """把 posture_lab 截的这一轮画面 POST 到后端（App「最近画面」用）。"""
        if not self.snapshot_url:
            return
        try:
            data = Path(path).read_bytes()
            if not data:
                return
            boundary = "----sbsnap" + uuid.uuid4().hex
            fields = {
                "device_id": self.device_id,
                "record_id": str(payload.get("record_id") or ""),
                "kind": str(payload.get("kind") or ""),
                "score": str(payload.get("score") or 0),
                "confidence": str(payload.get("confidence") or 0),
                "ts": str(payload.get("ts") or iso_now()),
            }
            body = bytearray()
            for key, value in fields.items():
                body += (
                    f"--{boundary}\r\n"
                    f'Content-Disposition: form-data; name="{key}"\r\n\r\n'
                    f"{value}\r\n"
                ).encode("utf-8")
            body += (
                f"--{boundary}\r\n"
                'Content-Disposition: form-data; name="file"; filename="frame.jpg"\r\n'
                "Content-Type: image/jpeg\r\n\r\n"
            ).encode("utf-8")
            body += data
            body += f"\r\n--{boundary}--\r\n".encode("utf-8")
            request = urllib.request.Request(
                f"{self.snapshot_url}/api/v1/app/posture/snapshot",
                data=bytes(body),
                headers={
                    "Content-Type": f"multipart/form-data; boundary={boundary}"
                },
                method="POST",
            )
            with urllib.request.urlopen(request, timeout=8) as response:
                response.read(200)
            print(
                f"[bridge] posture snapshot uploaded ({len(data)} bytes)",
                flush=True,
            )
        except Exception as exc:  # noqa: BLE001 - snapshot is best-effort
            print(f"[bridge] posture snapshot failed: {exc}", flush=True)

    def _handle_reminder_command(self, command: dict) -> None:
        request_id = str(command.get("request_id") or "")
        if not request_id:
            return
        scene = str(command.get("scene") or "drink")
        muted = bool(self.settings.get("muted"))
        reason: str | None = None
        if muted:
            action = "skipped"
            reason = "muted"
        elif self.audio_url:
            try:
                self._play_reminder_audio(scene, command.get("audio_url") or None)
                action = "spoken"
            except Exception as exc:  # noqa: BLE001 - any I/O failure is a skip
                print(f"[bridge] audio play failed: {exc}", flush=True)
                action = "skipped"
                reason = "audio_unavailable"
        else:
            action = "spoken"
        self.publish(
            "reminder",
            {
                "v": 1,
                "device_id": self.device_id,
                "event_id": str(uuid.uuid4()),
                "request_id": request_id,
                "scene": scene,
                "action": action,
                "voice_id": command.get("voice_id"),
                "reason": reason,
                "ts": iso_now(),
            },
        )
        print(f"[bridge] reminder {scene} -> {action}", flush=True)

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
        raw_event = None
        if self.args.format == "posture-events":
            # 无人轮次：作废上一次坐姿 —— 没人就不算坐姿、抽查算没人、也不播报。
            try:
                raw_event = json.loads(line)
            except (TypeError, ValueError):
                raw_event = None
            if (
                isinstance(raw_event, dict)
                and raw_event.get("type") == "round_captured"
                and (raw_event.get("data") or {}).get("pred")
                not in ("upright", "slouch")
            ):
                self.last_posture = None
                self.last_posture_at = 0.0
                self._finish_check_if_match(raw_event, None)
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
        snapshot_path = ""
        if message.suffix == "posture":
            snapshot_path = str(message.payload.pop("_snapshot", "") or "")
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
            self._maybe_remind_slouch(message.payload)
            if snapshot_path:
                self._upload_posture_snapshot(snapshot_path, message.payload)
            self._finish_check_if_match(raw_event, message.payload)

    def _emit_drink(
        self, kind: str, amount_g: float, away_minutes: int = 0
    ) -> None:
        amount = int(round(amount_g))
        if kind != "away" and amount <= 0:
            return
        payload = {
            "v": 1,
            "device_id": self.device_id,
            "event_id": str(uuid.uuid4()),
            "kind": kind,
            "amount_ml": max(0, amount),
            "away_minutes": max(0, away_minutes),
            "ts": iso_now(),
        }
        self.publish("drink", payload)
        detail = f"{amount} ml" if kind != "away" else f"away {away_minutes} min"
        print(f"[bridge] drink {kind} {detail}", flush=True)

    def _settled_candidate(self, weight: float, now: float):
        candidate = self._drink_candidate
        if candidate is None or abs(weight - candidate[0]) > self.drink_tolerance:
            candidate = (weight, now)
            self._drink_candidate = candidate
        return candidate

    def _update_drink(self, grams: float, now: float) -> None:
        """Lift/return and optional on-scale weight change detection.

        A stable weight >= min becomes the baseline. Lifting the bottle and
        returning it lower by >= trigger grams emits `drank`; returning higher
        emits `refill`; returning within tolerance means "picked up but did not
        drink" and emits nothing. A departure longer than away_minutes emits
        `away` and resets the baseline.

        Weight changes while the object stays on the scale are ambiguous (for
        example removing calibration weights), so by default they only update
        the baseline. Pass `--drink-on-scale` to count those as well.
        """
        if not self.drink_detect:
            return
        weight = max(0.0, float(grams))
        min_weight = self.drink_min_weight
        stable = self.drink_stable_seconds

        if self.drink_on_scale:
            self._update_drink_on_scale(weight, now)
            return

        if self._drink_state == "empty":
            if weight < min_weight:
                self._drink_candidate = None
                return
            candidate = self._settled_candidate(weight, now)
            if now - candidate[1] < stable:
                return
            self._drink_state = "present"
            self._drink_baseline = candidate[0]
            self._drink_candidate = None
            print(
                f"[bridge] drink baseline {self._drink_baseline:.1f} g",
                flush=True,
            )
            return

        if self._drink_state == "present":
            if weight < min_weight:
                self._drink_state = "lifted"
                self._drink_lifted_at = now
                self._drink_candidate = None
                print(
                    f"[bridge] drink lifted (baseline {self._drink_baseline:.1f} g)",
                    flush=True,
                )
                return
            candidate = self._settled_candidate(weight, now)
            if now - candidate[1] < stable:
                return
            stable_weight = candidate[0]
            self._drink_baseline = stable_weight
            self._drink_candidate = None
            return

        if self._drink_state == "lifted":
            if weight < min_weight:
                self._drink_candidate = None
                if (
                    self._drink_lifted_at is not None
                    and now - self._drink_lifted_at >= self.drink_away_minutes * 60
                ):
                    away = int(round((now - self._drink_lifted_at) / 60.0))
                    self._emit_drink("away", 0, away)
                    self._drink_state = "empty"
                    self._drink_baseline = None
                    self._drink_lifted_at = None
                return
            candidate = self._settled_candidate(weight, now)
            if now - candidate[1] < stable:
                return
            stable_weight = candidate[0]
            baseline = self._drink_baseline or stable_weight
            delta = baseline - stable_weight
            away = 0
            if self._drink_lifted_at is not None:
                away = int(round((now - self._drink_lifted_at) / 60.0))
            if delta >= self.drink_trigger:
                self._emit_drink("drank", delta, away)
            elif delta <= -self.drink_trigger:
                self._emit_drink("refill", -delta, away)
            self._drink_state = "present"
            self._drink_baseline = stable_weight
            self._drink_lifted_at = None
            self._drink_candidate = None

    def _update_drink_on_scale(self, weight: float, now: float) -> None:
        """Track pure stable weight deltas, without lift/return semantics.

        This is for a bottle that stays on the scale while the user drinks or
        pours water, or for lab tests that use weights as a water stand-in.
        Every stable decrease >= trigger is `drank`; every stable increase is
        `refill`. The weight may legitimately go below the lift threshold or
        even to zero, so `drink_min_weight` is intentionally not applied here.
        """
        if self._drink_state == "empty":
            candidate = self._settled_candidate(weight, now)
            if now - candidate[1] < self.drink_stable_seconds:
                return
            self._drink_state = "present"
            self._drink_baseline = candidate[0]
            self._drink_candidate = None
            print(
                f"[bridge] drink baseline {self._drink_baseline:.1f} g",
                flush=True,
            )
            return

        candidate = self._settled_candidate(weight, now)
        if now - candidate[1] < self.drink_stable_seconds:
            return
        stable_weight = candidate[0]
        baseline = (
            self._drink_baseline
            if self._drink_baseline is not None
            else stable_weight
        )
        delta = baseline - stable_weight
        if delta >= self.drink_trigger:
            self._emit_drink("drank", delta)
        elif delta <= -self.drink_trigger:
            self._emit_drink("refill", -delta)
        self._drink_baseline = stable_weight
        self._drink_candidate = None

    def _poll_weight_once(self) -> None:
        if not self.weight_url:
            return
        url = (
            self.weight_url
            if self.weight_url.endswith("/weight")
            else f"{self.weight_url}/weight"
        )
        try:
            with urllib.request.urlopen(url, timeout=3) as response:
                data = json.loads(response.read().decode("utf-8"))
            if not isinstance(data, dict) or not data.get("ok") or not data.get("ready"):
                raise ValueError("board reports ready=false")
            grams = float(data["weight_g"])
        except Exception as exc:  # noqa: BLE001 - HTTP/JSON/board error
            self._weight_failures += 1
            if self._weight_ok or self._weight_failures == 1:
                print(f"[bridge] weight poll failed ({url}): {exc}", flush=True)
            self._weight_ok = False
            return
        value = max(0, int(round(grams)))
        self.last_telemetry.weight_g = value
        self._update_drink(grams, time.monotonic())
        if not self._weight_ok:
            print(f"[bridge] weight {value} g from {url}", flush=True)
        self._weight_ok = True
        self._weight_failures = 0

    def _weight_loop(self) -> None:
        while not self.stop_event.is_set():
            self._poll_weight_once()
            self.stop_event.wait(self.weight_interval)

    def _poll_tds_once(self) -> None:
        if not self.tds_url:
            return
        url = (
            self.tds_url
            if self.tds_url.endswith("/tds")
            else f"{self.tds_url}/tds"
        )
        try:
            with urllib.request.urlopen(url, timeout=3) as response:
                data = json.loads(response.read().decode("utf-8"))
            if not isinstance(data, dict) or not data.get("ok") or not data.get("ready"):
                raise ValueError("board reports ready=false")
            millivolts = float(data["mv"])
        except Exception as exc:  # noqa: BLE001 - HTTP/JSON/board error
            self._tds_failures += 1
            if self._tds_ok or self._tds_failures == 1:
                print(f"[bridge] tds poll failed ({url}): {exc}", flush=True)
            self._tds_ok = False
            return

        in_water = millivolts < self.tds_air_mv
        if not in_water:
            # 探头不在水里：不再更新 ppm/心跳水质，只保留最近一次有效数据。
            if self._tds_in_water or not self._tds_ok:
                print(
                    f"[bridge] tds {millivolts:.2f} mV >= {self.tds_air_mv:.0f} mV"
                    " -> 探头不在水中，暂停检测",
                    flush=True,
                )
            self._tds_in_water = False
            self.last_telemetry.tds_active = False
            self.last_telemetry.tds_last_ppm = self._tds_last_ppm
            self.last_telemetry.tds_last_at = self._tds_last_at
            self._tds_failures = 0
            return

        ppm = tds_ppm_from_mv(millivolts)
        self.last_telemetry.tds_ppm = ppm
        self._tds_in_water = True
        self._tds_last_ppm = ppm
        self._tds_last_at = iso_now()
        self.last_telemetry.tds_active = True
        self.last_telemetry.tds_last_ppm = ppm
        self.last_telemetry.tds_last_at = self._tds_last_at
        if not self._tds_ok:
            # First usable sample: now it is honest to advertise TDS. Only
            # tds_ppm is included; temperature/turbidity/battery stay absent.
            self.profile = replace(
                self.profile,
                has_water=True,
                water_fields=frozenset({"tds_ppm"}),
            )
            print(f"[bridge] tds {millivolts:.2f} mV -> {ppm} ppm from {url}", flush=True)
        elif self._last_logged_tds is None or abs(ppm - self._last_logged_tds) >= 10:
            print(f"[bridge] tds {millivolts:.2f} mV -> {ppm} ppm", flush=True)
        self._last_logged_tds = ppm
        self._tds_ok = True
        self._tds_failures = 0

    def _tds_loop(self) -> None:
        while not self.stop_event.is_set():
            self._poll_tds_once()
            self.stop_event.wait(self.tds_interval)

    def _heartbeat_once(self) -> None:
        if not self.presence:
            return
        if (
            time.monotonic() - self.last_heartbeat_at
            < self.args.heartbeat_interval
        ):
            return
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
                ip=self.board_ip,
                ssid="lab-bridge",
            ),
        )
        self.last_heartbeat_at = time.monotonic()

    def _heartbeat_loop(self) -> None:
        # Without this, `--follow` sources never reach _hold(), so no heartbeat
        # is published at all and the backend marks the device offline after
        # device_offline_after_seconds (90 s).
        while not self.stop_event.is_set():
            self._heartbeat_once()
            self.stop_event.wait(1.0)

    def _hold(self) -> None:
        print("[bridge] 输入结束，--hold 保持在线（Ctrl-C 退出）", flush=True)
        while not self.stop_event.is_set():
            self._heartbeat_once()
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
        if self.weight_url:
            threading.Thread(target=self._weight_loop, daemon=True).start()
        if self.tds_url:
            threading.Thread(target=self._tds_loop, daemon=True).start()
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

        # `--follow` never reaches _hold(), so posture-event bridges (no
        # firmware heartbeats on the wire) need their own heartbeat thread or
        # the backend marks the device offline after 90 s. Serial/SBJSON
        # sources usually carry their own heartbeat lines, so only opt in when
        # the caller asked for it (posture-events or --hold).
        if self.presence and (
            self.args.format == "posture-events" or self.args.hold
        ):
            threading.Thread(target=self._heartbeat_loop, daemon=True).start()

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
