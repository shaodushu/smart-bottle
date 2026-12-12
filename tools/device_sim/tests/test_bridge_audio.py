from __future__ import annotations

import tempfile
import threading
import unittest
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import parse_qs, urlparse

from sb_sim.bridge import Bridge


def _args(**overrides):
    values = {
        "model": "desk-dock-s3",
        "device_id": "test-dock-01",
        "name": None,
        "firmware": "0.1.0",
        "presence": True,
        "synthesize_hello": True,
        "format": "sbjson",
        "mqtt_password_env": "TEST_MQTT_PASSWORD",
        "dry_run": True,
        "jsonl": None,
        "mqtt_transport": "tcp",
        "mqtt_ws_path": "/mqtt",
        "audio_url": "",
        "audio_timeout": 2.0,
        "tts": False,
        "tts_voice": "Tingting",
        "tts_drink_text": "该喝水啦。",
        "tts_posture_text": "坐直一点。",
        "audio_clip_dir": "",
        "audio_serve_host": "",
        "slouch_remind": False,
        "slouch_cooldown": 15.0,
    }
    values.update(overrides)
    return SimpleNamespace(**values)


class BridgeAudioTests(unittest.TestCase):
    def _bridge(self, audio_url: str = "", **overrides) -> tuple[Bridge, list]:
        bridge = Bridge(_args(audio_url=audio_url, **overrides))  # type: ignore[arg-type]
        sent: list = []
        bridge.publish = lambda suffix, payload, **kwargs: sent.append(  # type: ignore[method-assign]
            (suffix, payload)
        )
        return bridge, sent

    def test_ack_spoken_after_audio(self) -> None:
        bridge, sent = self._bridge()
        bridge._play_reminder_audio = lambda scene: None  # type: ignore[method-assign]
        bridge._handle_reminder_command({"request_id": "r1", "scene": "drink"})
        self.assertEqual(sent[0][0], "reminder")
        self.assertEqual(sent[0][1]["action"], "spoken")
        self.assertIsNone(sent[0][1]["reason"])

    def test_audio_failure_reports_skipped(self) -> None:
        bridge, sent = self._bridge(audio_url="http://127.0.0.1:1")

        def fail(scene: str) -> None:
            raise OSError("board unreachable")

        bridge._play_reminder_audio = fail  # type: ignore[method-assign]
        bridge._handle_reminder_command({"request_id": "r2", "scene": "posture"})
        self.assertEqual(sent[0][1]["action"], "skipped")
        self.assertEqual(sent[0][1]["reason"], "audio_unavailable")

    def test_muted_skips_without_playback(self) -> None:
        bridge, sent = self._bridge()
        bridge.settings["muted"] = True
        called: list[str] = []
        bridge._play_reminder_audio = lambda scene: called.append(scene)  # type: ignore[method-assign]
        bridge._handle_reminder_command({"request_id": "r3", "scene": "drink"})
        self.assertEqual(called, [])
        self.assertEqual(sent[0][1]["action"], "skipped")
        self.assertEqual(sent[0][1]["reason"], "muted")

    def test_play_url_carries_scene_and_volume(self) -> None:
        seen: dict = {}

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:  # noqa: N802
                seen["path"] = self.path
                body = b'{"scene":"drink","volume":35,"ok":true}'
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args) -> None:
                pass

        server = HTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.handle_request, daemon=True)
        thread.start()
        try:
            bridge, sent = self._bridge(
                audio_url=f"http://127.0.0.1:{server.server_port}"
            )
            bridge.settings["volume"] = 35
            bridge._handle_reminder_command(
                {"request_id": "r4", "scene": "drink"}
            )
            thread.join(timeout=2)
        finally:
            server.server_close()

        query = parse_qs(urlparse(seen["path"]).query)
        self.assertEqual(query["scene"], ["drink"])
        self.assertEqual(query["volume"], ["35"])
        self.assertEqual(sent[0][1]["action"], "spoken")

    def test_clip_dir_preferred_over_tts(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "drink.wav").write_bytes(b"RIFFtest")
            bridge = Bridge(_args(tts=True, audio_clip_dir=tmp))  # type: ignore[arg-type]
            self.assertEqual(bridge._resolve_audio("drink"), b"RIFFtest")

    def test_tts_failure_falls_back_to_tones(self) -> None:
        bridge = Bridge(_args(tts=True))  # type: ignore[arg-type]

        def boom(scene: str) -> bytes:
            raise RuntimeError("say unavailable")

        bridge._synthesize_tts = boom  # type: ignore[method-assign]
        self.assertEqual(bridge._resolve_audio("drink"), b"")

    def test_wav_bridge_serves_clip_and_uses_playurl(self) -> None:
        seen: dict = {}

        class Board(BaseHTTPRequestHandler):
            def do_GET(self) -> None:  # noqa: N802
                seen["path"] = self.path
                body = b'{"ok":true}'
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args) -> None:
                pass

        board = HTTPServer(("127.0.0.1", 0), Board)
        thread = threading.Thread(target=board.handle_request, daemon=True)
        thread.start()
        wav_bytes = b"RIFF....WAVEdata"
        bridge: Bridge | None = None
        try:
            with tempfile.TemporaryDirectory() as tmp:
                (Path(tmp) / "posture.wav").write_bytes(wav_bytes)
                bridge, sent = self._bridge(
                    audio_url=f"http://127.0.0.1:{board.server_port}",
                    audio_clip_dir=tmp,
                )
                bridge.settings["volume"] = 42
                bridge._handle_reminder_command(
                    {"request_id": "r5", "scene": "posture"}
                )
            thread.join(timeout=2)
            self.assertTrue(seen["path"].startswith("/playurl?"))
            query = parse_qs(urlparse(seen["path"]).query)
            self.assertEqual(query["volume"], ["42"])
            clip_url = query["url"][0]
            with urllib.request.urlopen(clip_url, timeout=2) as response:
                self.assertEqual(response.read(), wav_bytes)
            self.assertEqual(sent[0][1]["action"], "spoken")
        finally:
            board.server_close()
            if bridge is not None and bridge._audio_server is not None:
                bridge._audio_server.shutdown()
                bridge._audio_server.server_close()


    def test_slouch_hook_respects_kind_and_cooldown(self) -> None:
        bridge = Bridge(
            _args(slouch_remind=True, audio_url="http://127.0.0.1:1")
        )  # type: ignore[arg-type]
        bridge.slouch_cooldown = 30.0
        self.assertTrue(bridge._slouch_due({"kind": "slouch", "score": 40}))
        self.assertFalse(bridge._slouch_due({"kind": "slouch", "score": 40}))
        bridge._last_slouch_audio_at = float("-inf")
        self.assertFalse(bridge._slouch_due({"kind": "upright", "score": 95}))

    def test_slouch_hook_disabled_by_default(self) -> None:
        bridge = Bridge(_args(audio_url="http://127.0.0.1:1"))  # type: ignore[arg-type]
        self.assertFalse(bridge._slouch_due({"kind": "slouch", "score": 40}))


if __name__ == "__main__":
    unittest.main()
