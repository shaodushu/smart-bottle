from __future__ import annotations

import unittest

from sb_sim.profiles import get_profile
from sb_sim.protocol import (
    normalize_posture_event,
    normalize_sbjson_line,
)


class ProtocolTests(unittest.TestCase):
    def setUp(self) -> None:
        self.dock = get_profile("desk-dock-s3")
        self.base = get_profile("bottle-base-c3")

    def test_sbjson_prefix_and_ansi(self) -> None:
        message = normalize_sbjson_line(
            '\x1b[0mSBJSON:{"type":"heartbeat","weight_g":388}\r\n',
            device_id="wokwi-dock-01",
            profile=self.dock,
        )
        self.assertIsNotNone(message)
        assert message is not None
        self.assertEqual(message.suffix, "heartbeat")
        self.assertEqual(message.payload["weight_g"], 388)
        self.assertEqual(message.payload["device_id"], "wokwi-dock-01")
        self.assertEqual(message.payload["model"], "desk-dock-s3")
        self.assertIn("ts", message.payload)

    def test_boot_logs_are_ignored(self) -> None:
        self.assertIsNone(
            normalize_sbjson_line(
                "rst:0x1 (POWERON),boot:0x8 (SPI_FAST_FLASH_BOOT)",
                device_id="wokwi-dock-01",
                profile=self.dock,
            )
        )

    def test_top_level_telemetry_is_wrapped(self) -> None:
        message = normalize_sbjson_line(
            '{"type":"telemetry","weight_g":420,"water_temp_c":25.2}',
            device_id="wokwi-dock-01",
            profile=self.dock,
        )
        self.assertIsNotNone(message)
        assert message is not None
        self.assertEqual(message.suffix, "lab/telemetry")
        self.assertEqual(message.payload["readings"]["weight_g"], 420)
        self.assertEqual(message.payload["readings"]["water_temp_c"], 25.2)

    def test_hello_fills_chip_and_name(self) -> None:
        message = normalize_sbjson_line(
            '{"type":"hello","fw_version":"0.1.0"}',
            device_id="wokwi-base-01",
            profile=self.base,
            default_name="Wokwi 检测底座",
        )
        self.assertIsNotNone(message)
        assert message is not None
        self.assertEqual(message.payload["chip"], "esp32c3")
        self.assertEqual(message.payload["name"], "Wokwi 检测底座")

    def test_status_defaults_online(self) -> None:
        message = normalize_sbjson_line(
            '{"type":"status"}',
            device_id="wokwi-dock-01",
            profile=self.dock,
        )
        self.assertIsNotNone(message)
        assert message is not None
        self.assertTrue(message.payload["online"])

    def test_posture_events_map_to_formal_records(self) -> None:
        labeled = normalize_posture_event(
            '{"ts_iso":"2026-12-06T10:00:00Z","type":"round_labeled",'
            '"data":{"round_idx":3,"pred":"slouch","gt":"slouch",'
            '"confidence":"high","score":57,"alert":true}}',
            device_id="lab-posture-01",
            profile=self.dock,
        )
        self.assertIsNotNone(labeled)
        assert labeled is not None
        self.assertEqual(labeled.suffix, "posture")
        self.assertEqual(labeled.payload["kind"], "slouch")
        self.assertEqual(labeled.payload["score"], 57)
        self.assertEqual(labeled.payload["confidence"], 0.9)
        self.assertEqual(labeled.payload["record_id"], "lab-posture-01:3:2026-12-06T10:00:00Z")

        alert = normalize_posture_event(
            '{"type":"alert","data":{"round_idx":3,"state":"slouch","streak":2}}',
            device_id="lab-posture-01",
            profile=self.dock,
        )
        self.assertIsNone(alert)

        frame = normalize_posture_event(
            '{"type":"round_start","data":{"round_idx":1}}',
            device_id="lab-posture-01",
            profile=self.dock,
        )
        self.assertIsNone(frame)

    def test_round_captured_also_forwards(self) -> None:
        captured = normalize_posture_event(
            '{"ts_iso":"2026-12-06T10:01:00Z","type":"round_captured",'
            '"data":{"round_idx":4,"n_person":5,"n_slouch":4,"n_upright":1,'
            '"n_none":0,"pred":"slouch","confidence":"high","score":61}}',
            device_id="s3cam-posture-01",
            profile=self.dock,
        )
        self.assertIsNotNone(captured)
        assert captured is not None
        self.assertEqual(captured.suffix, "posture")
        self.assertEqual(captured.payload["kind"], "slouch")
        self.assertEqual(captured.payload["score"], 61)
        self.assertEqual(captured.payload["confidence"], 0.9)
        self.assertEqual(
            captured.payload["record_id"],
            "s3cam-posture-01:4:2026-12-06T10:01:00Z",
        )

        # Captured round without an explicit score still maps, with the
        # per-kind fallback.
        no_score = normalize_posture_event(
            '{"type":"round_captured","data":{"round_idx":5,"pred":"upright",'
            '"confidence":"low"}}',
            device_id="s3cam-posture-01",
            profile=self.dock,
        )
        self.assertIsNotNone(no_score)
        assert no_score is not None
        self.assertEqual(no_score.payload["score"], 90)
        self.assertEqual(no_score.payload["confidence"], 0.5)

        # A round where nobody was in frame carries no result.
        none_pred = normalize_posture_event(
            '{"type":"round_captured","data":{"round_idx":6,"pred":"none",'
            '"confidence":"low","score":0}}',
            device_id="s3cam-posture-01",
            profile=self.dock,
        )
        self.assertIsNone(none_pred)


if __name__ == "__main__":
    unittest.main()
