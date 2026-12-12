from __future__ import annotations

import json
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from types import SimpleNamespace

from sb_sim.bridge import Bridge, tds_ppm_from_mv
from sb_sim.profiles import Telemetry, build_heartbeat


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
        "weight_url": "",
        "weight_interval": 5.0,
        "tds_url": "",
        "tds_interval": 5.0,
        "calibration_error_g": None,
        "no_water": False,
        "drink_detect": False,
        "drink_on_scale": False,
        "drink_min_weight_g": 10.0,
        "drink_trigger_g": 15.0,
        "drink_tolerance_g": 5.0,
        "drink_stable_seconds": 3.0,
        "drink_away_minutes": 20.0,
        "heartbeat_interval": 30.0,
        "command_policy": "synthesize",
    }
    values.update(overrides)
    return SimpleNamespace(**values)


class _WeightServer:
    def __init__(self, payload: dict | None, status: int = 200) -> None:
        self.seen_paths: list[str] = []
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:  # noqa: N802
                outer.seen_paths.append(self.path)
                body = (
                    json.dumps(payload).encode("utf-8")
                    if payload is not None
                    else b"{}"
                )
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args) -> None:
                pass

        self.server = HTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.server.handle_request, daemon=True)

    def __enter__(self) -> str:
        self.thread.start()
        return f"http://127.0.0.1:{self.server.server_port}"

    def __exit__(self, *exc_info) -> None:
        self.thread.join(timeout=2)
        self.server.server_close()


class BridgeWeightTests(unittest.TestCase):
    def _bridge(self, base_url: str, **overrides) -> tuple[Bridge, list]:
        bridge = Bridge(_args(weight_url=base_url, **overrides))  # type: ignore[arg-type]
        sent: list = []
        bridge.publish = lambda suffix, payload, **kwargs: sent.append(  # type: ignore[method-assign]
            (suffix, payload)
        )
        return bridge, sent

    def test_poll_updates_heartbeat_weight(self) -> None:
        payload = {
            "ok": True,
            "ready": True,
            "raw": 496906,
            "weight_g": 123.6,
            "scale": 401.39,
            "offset": 416628,
        }
        with _WeightServer(payload) as base_url:
            bridge, sent = self._bridge(base_url)
            bridge._poll_weight_once()
            self.assertEqual(bridge.last_telemetry.weight_g, 124)
            bridge._heartbeat_once()

        self.assertEqual(sent[0][0], "heartbeat")
        self.assertEqual(sent[0][1]["weight_g"], 124)
        self.assertEqual(sent[0][1]["calibration_error_g"], 1.2)

    def test_negative_grams_clamp_to_zero(self) -> None:
        payload = {"ok": True, "ready": True, "weight_g": -3.2}
        with _WeightServer(payload) as base_url:
            bridge, _sent = self._bridge(base_url)
            bridge._poll_weight_once()
        self.assertEqual(bridge.last_telemetry.weight_g, 0)

    def test_poll_failure_keeps_last_weight(self) -> None:
        with _WeightServer(None, status=500) as base_url:
            bridge, _sent = self._bridge(base_url)
            bridge.last_telemetry.weight_g = 200
            bridge._poll_weight_once()
        self.assertEqual(bridge.last_telemetry.weight_g, 200)
        self.assertFalse(bridge._weight_ok)

    def test_ready_false_keeps_last_weight(self) -> None:
        payload = {"ok": True, "ready": False, "raw": 0, "weight_g": 0.0}
        with _WeightServer(payload) as base_url:
            bridge, _sent = self._bridge(base_url)
            bridge.last_telemetry.weight_g = 88
            bridge._poll_weight_once()
        self.assertEqual(bridge.last_telemetry.weight_g, 88)

    def test_explicit_weight_path_is_not_duplicated(self) -> None:
        payload = {"ok": True, "ready": True, "weight_g": 42.0}
        server = _WeightServer(payload)
        with server as base_url:
            bridge, _sent = self._bridge(f"{base_url}/weight")
            bridge._poll_weight_once()
        self.assertEqual(bridge.last_telemetry.weight_g, 42)
        self.assertEqual(server.seen_paths, ["/weight"])


class BridgeDrinkTests(unittest.TestCase):
    def _bridge(self, **overrides) -> tuple[Bridge, list]:
        overrides.setdefault("drink_detect", True)
        overrides.setdefault("weight_url", "http://127.0.0.1:1")
        bridge = Bridge(_args(**overrides))  # type: ignore[arg-type]
        sent: list = []
        bridge.publish = lambda suffix, payload, **kwargs: sent.append(  # type: ignore[method-assign]
            (suffix, payload)
        )
        return bridge, sent

    @staticmethod
    def _feed(bridge: Bridge, samples: list[tuple[float, float]]) -> None:
        for now, grams in samples:
            bridge._update_drink(grams, now)

    @staticmethod
    def _baseline(bridge: Bridge, grams: float = 300.0) -> None:
        BridgeDrinkTests._feed(
            bridge, [(0.0, grams), (1.0, grams), (2.0, grams), (3.0, grams)]
        )

    def test_lift_and_return_lower_emits_drank(self) -> None:
        bridge, sent = self._bridge()
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 0.0), (11.0, 0.0)])
        self._feed(bridge, [(12.0, 280.0), (13.0, 280.0), (15.0, 280.0)])
        drinks = [p for s, p in sent if s == "drink"]
        self.assertEqual(len(drinks), 1)
        self.assertEqual(drinks[0]["kind"], "drank")
        self.assertEqual(drinks[0]["amount_ml"], 20)
        self.assertEqual(drinks[0]["away_minutes"], 0)
        self.assertEqual(bridge._drink_baseline, 280.0)

    def test_lift_and_return_same_does_not_count(self) -> None:
        bridge, sent = self._bridge()
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 0.0), (12.0, 300.0), (13.0, 300.0), (15.0, 300.0)])
        self.assertEqual([p for s, p in sent if s == "drink"], [])

    def test_on_scale_drop_emits_drank_with_opt_in(self) -> None:
        bridge, sent = self._bridge(drink_on_scale=True)
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 280.0), (11.0, 280.0), (13.0, 280.0)])
        drinks = [p for s, p in sent if s == "drink"]
        self.assertEqual(len(drinks), 1)
        self.assertEqual(drinks[0]["kind"], "drank")
        self.assertEqual(drinks[0]["amount_ml"], 20)

    def test_on_scale_drop_below_min_weight_emits_drank(self) -> None:
        """Real 2026-12-12 case: 59.5 g -> 8.8 g while staying on the scale.

        The old on-scale path still applied the 10 g lift threshold and
        treated the final 8.8 g as "lifted", so the 50 g drink was lost.
        """
        bridge, sent = self._bridge(drink_on_scale=True)
        self._baseline(bridge, grams=59.5)
        self._feed(bridge, [(10.0, 8.8), (11.0, 8.8), (13.0, 8.8)])
        drinks = [p for s, p in sent if s == "drink"]
        self.assertEqual(len(drinks), 1)
        self.assertEqual(drinks[0]["kind"], "drank")
        self.assertEqual(drinks[0]["amount_ml"], 51)
        self.assertEqual(bridge._drink_state, "present")
        self.assertEqual(bridge._drink_baseline, 8.8)

    def test_on_scale_can_start_at_zero_and_count_both_directions(self) -> None:
        bridge, sent = self._bridge(drink_on_scale=True)
        self._baseline(bridge, grams=0.0)
        self._feed(bridge, [(10.0, 50.0), (11.0, 50.0), (13.0, 50.0)])
        self._feed(bridge, [(20.0, 0.0), (21.0, 0.0), (23.0, 0.0)])
        drinks = [p for s, p in sent if s == "drink"]
        self.assertEqual([p["kind"] for p in drinks], ["refill", "drank"])
        self.assertEqual([p["amount_ml"] for p in drinks], [50, 50])
        self.assertEqual(bridge._drink_baseline, 0.0)

    def test_on_scale_drop_is_ignored_by_default(self) -> None:
        bridge, sent = self._bridge()
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 280.0), (11.0, 280.0), (13.0, 280.0)])
        self.assertEqual([p for s, p in sent if s == "drink"], [])
        self.assertEqual(bridge._drink_baseline, 280.0)
        self.assertEqual(bridge._drink_state, "present")

    def test_removing_weights_in_steps_does_not_emit_drinks(self) -> None:
        """2026-12-12 real false-positive: 202 -> 101 -> 50 -> 29 -> 0 g.

        Taking calibration weights off the scale produced several stable
        drops; without --drink-on-scale none of them may count as drinking.
        """
        bridge, sent = self._bridge()
        self._baseline(bridge, grams=202.0)
        self._feed(
            bridge,
            [
                (10.0, 101.0),
                (11.0, 101.0),
                (13.0, 101.0),
                (20.0, 50.0),
                (21.0, 50.0),
                (23.0, 50.0),
                (30.0, 29.0),
                (31.0, 29.0),
                (33.0, 29.0),
                (40.0, 0.0),
                (41.0, 0.0),
            ],
        )
        self.assertEqual([p for s, p in sent if s == "drink"], [])
        self.assertEqual(bridge._drink_state, "lifted")

    def test_return_higher_emits_refill(self) -> None:
        bridge, sent = self._bridge()
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 0.0), (12.0, 320.0), (13.0, 320.0), (15.0, 320.0)])
        drinks = [p for s, p in sent if s == "drink"]
        self.assertEqual(len(drinks), 1)
        self.assertEqual(drinks[0]["kind"], "refill")
        self.assertEqual(drinks[0]["amount_ml"], 20)

    def test_weight_below_explicit_threshold_is_ignored(self) -> None:
        bridge, sent = self._bridge(drink_min_weight_g=80.0)
        self._feed(bridge, [(0.0, 50.0), (1.0, 50.0), (2.0, 50.0), (3.0, 50.0)])
        self._feed(bridge, [(4.0, 0.0)])
        self.assertEqual([p for s, p in sent if s == "drink"], [])
        self.assertEqual(bridge._drink_state, "empty")

    def test_light_bottle_returned_below_80g_still_counts(self) -> None:
        """Real 2026-12-12 case: 81.8 g baseline, returned at 61.8 g.

        The old default min-weight of 80 g kept the state in `lifted` and
        dropped the event. The absence threshold must be low enough for a
        small bottle.
        """
        bridge, sent = self._bridge()
        self._baseline(bridge, grams=81.8)
        self._feed(bridge, [(10.0, 0.0), (11.0, 0.0)])
        self._feed(bridge, [(12.0, 61.8), (13.0, 61.8), (15.0, 61.8)])
        drinks = [p for s, p in sent if s == "drink"]
        self.assertEqual(len(drinks), 1)
        self.assertEqual(drinks[0]["kind"], "drank")
        self.assertEqual(drinks[0]["amount_ml"], 20)
        self.assertEqual(bridge._drink_state, "present")
        self.assertEqual(bridge._drink_baseline, 61.8)

    def test_return_must_be_stable_before_counting(self) -> None:
        bridge, sent = self._bridge()
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 0.0), (12.0, 280.0), (13.0, 280.0)])
        self.assertEqual([p for s, p in sent if s == "drink"], [])
        self._feed(bridge, [(15.0, 280.0)])
        self.assertEqual(len([p for s, p in sent if s == "drink"]), 1)

    def test_one_event_per_return(self) -> None:
        bridge, sent = self._bridge()
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 0.0), (12.0, 280.0), (13.0, 280.0), (15.0, 280.0)])
        self._feed(bridge, [(20.0, 280.0), (23.0, 280.0), (26.0, 280.0)])
        self.assertEqual(len([p for s, p in sent if s == "drink"]), 1)

    def test_long_absence_emits_away_and_resets_baseline(self) -> None:
        bridge, sent = self._bridge()
        self._baseline(bridge)
        self._feed(bridge, [(10.0, 0.0), (1300.0, 0.0)])
        events = [p for s, p in sent if s == "drink"]
        self.assertEqual(len(events), 1)
        self.assertEqual(events[0]["kind"], "away")
        self.assertEqual(events[0]["amount_ml"], 0)
        self.assertEqual(events[0]["away_minutes"], 22)
        self.assertEqual(bridge._drink_state, "empty")
        self._feed(bridge, [(1301.0, 300.0), (1302.0, 300.0), (1304.0, 300.0)])
        self.assertEqual(len([p for s, p in sent if s == "drink"]), 1)

    def test_no_water_omits_water_fields(self) -> None:
        bridge, _sent = self._bridge(no_water=True)
        heartbeat = build_heartbeat(
            device_id="test-dock-01",
            profile=bridge.profile,
            firmware="0.1.0",
            telemetry=Telemetry(),
            rssi_dbm=-50,
            uptime_s=1,
            free_heap_bytes=1,
            ip="127.0.0.1",
            ssid="lab",
        )
        for key in ("water_temp_c", "tds_ppm", "turbidity_ntu", "battery_pct"):
            self.assertNotIn(key, heartbeat)
        self.assertIn("weight_g", heartbeat)

    def test_calibration_error_override(self) -> None:
        bridge, _sent = self._bridge(calibration_error_g=0.1)
        self.assertEqual(bridge.last_telemetry.calibration_error_g, 0.1)
        heartbeat = build_heartbeat(
            device_id="test-dock-01",
            profile=bridge.profile,
            firmware="0.1.0",
            telemetry=bridge.last_telemetry,
            rssi_dbm=-50,
            uptime_s=1,
            free_heap_bytes=1,
            ip="127.0.0.1",
            ssid="lab",
        )
        self.assertEqual(heartbeat["calibration_error_g"], 0.1)

    def test_measure_water_rejected_without_sensor(self) -> None:
        bridge, sent = self._bridge(no_water=True)
        bridge._handle_device_command(
            {"request_id": "r-water", "type": "measure_water"}
        )
        self.assertEqual(sent[0][0], "command/result")
        self.assertFalse(sent[0][1]["ok"])
        self.assertEqual(sent[0][1]["error"], "water_sensor_unavailable")


class BridgeTdsTests(unittest.TestCase):
    def _bridge(self, base_url: str = "", **overrides) -> tuple[Bridge, list]:
        overrides.setdefault("tds_url", base_url)
        bridge = Bridge(_args(**overrides))  # type: ignore[arg-type]
        sent: list = []
        bridge.publish = lambda suffix, payload, **kwargs: sent.append(  # type: ignore[method-assign]
            (suffix, payload)
        )
        return bridge, sent

    def test_formula_matches_existing_sketch_curve(self) -> None:
        self.assertEqual(tds_ppm_from_mv(314), 68)
        self.assertEqual(tds_ppm_from_mv(2400), 668)
        self.assertEqual(tds_ppm_from_mv(-1), 0)

    def test_poll_publishes_tds_only_once_available(self) -> None:
        payload = {
            "ok": True,
            "ready": True,
            "addr": "0x48",
            "channel": "AIN1",
            "raw": 2512,
            "mv": 314.0,
        }
        with _WeightServer(payload) as base_url:
            bridge, sent = self._bridge(base_url)
            # Before the first sample, do not advertise fake simulator water.
            bridge._heartbeat_once()
            self.assertNotIn("tds_ppm", sent[0][1])
            bridge._poll_tds_once()
            bridge.last_heartbeat_at = 0
            bridge._heartbeat_once()

        self.assertEqual(bridge.last_telemetry.tds_ppm, 68)
        heartbeat = sent[-1][1]
        self.assertEqual(heartbeat["tds_ppm"], 68)
        for key in ("water_temp_c", "turbidity_ntu", "battery_pct"):
            self.assertNotIn(key, heartbeat)
        self.assertIn("weight_g", heartbeat)

    def test_explicit_tds_path_is_not_duplicated(self) -> None:
        payload = {"ok": True, "ready": True, "mv": 314.0}
        server = _WeightServer(payload)
        with server as base_url:
            bridge, _sent = self._bridge(f"{base_url}/tds")
            bridge._poll_tds_once()
        self.assertEqual(bridge.last_telemetry.tds_ppm, 68)
        self.assertEqual(server.seen_paths, ["/tds"])

    def test_poll_failure_keeps_last_ppm(self) -> None:
        with _WeightServer(None, status=500) as base_url:
            bridge, _sent = self._bridge(base_url)
            bridge.last_telemetry.tds_ppm = 68
            bridge._tds_ok = True
            bridge._poll_tds_once()
        self.assertEqual(bridge.last_telemetry.tds_ppm, 68)
        self.assertFalse(bridge._tds_ok)

    def test_measure_water_uses_real_ppm(self) -> None:
        payload = {"ok": True, "ready": True, "mv": 2400.0}
        with _WeightServer(payload) as base_url:
            bridge, sent = self._bridge(base_url)
            bridge._poll_tds_once()
        bridge._handle_device_command(
            {"request_id": "r-water", "type": "measure_water"}
        )
        result = next(p for s, p in sent if s == "command/result")
        self.assertTrue(result["ok"])
        self.assertEqual(result["data"], {"ppm": 668})

    def test_measure_water_rejected_before_first_sample(self) -> None:
        bridge, sent = self._bridge("http://127.0.0.1:1")
        bridge._handle_device_command(
            {"request_id": "r-water", "type": "measure_water"}
        )
        self.assertFalse(sent[0][1]["ok"])
        self.assertEqual(sent[0][1]["error"], "water_sensor_unavailable")

    def test_tds_url_conflicts_with_no_water(self) -> None:
        with self.assertRaises(SystemExit):
            Bridge(  # type: ignore[arg-type]
                _args(tds_url="http://127.0.0.1:1", no_water=True)
            )


if __name__ == "__main__":
    unittest.main()
