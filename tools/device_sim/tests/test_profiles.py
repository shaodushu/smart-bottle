from __future__ import annotations

import unittest

from sb_sim.profiles import (
    Telemetry,
    build_heartbeat,
    build_hello,
    build_lab_telemetry,
    get_profile,
)


class ProfileTests(unittest.TestCase):
    def test_desk_dock_identity_and_weight(self) -> None:
        profile = get_profile("desk-dock-s3")
        self.assertEqual(profile.chip, "esp32s3")
        self.assertTrue(profile.has_weight)
        hello = build_hello(
            device_id="sim-dock-01",
            profile=profile,
            firmware="1.0.0",
            name=None,
            mac="aa:bb:cc:dd:ee:ff",
        )
        self.assertEqual(hello["chip"], "esp32s3")
        self.assertEqual(hello["name"], "模拟桌面基座")
        heartbeat = build_heartbeat(
            device_id="sim-dock-01",
            profile=profile,
            firmware="1.0.0",
            telemetry=Telemetry(weight_g=501),
            rssi_dbm=-50,
            uptime_s=3,
            free_heap_bytes=1000,
            ip="127.0.0.1",
            ssid="sim-wifi",
        )
        self.assertEqual(heartbeat["weight_g"], 501)
        # The real dock sketch reports water fields too; one simulated device
        # can cover both weight and water for the app demo.
        self.assertEqual(heartbeat["tds_ppm"], 138)
        self.assertEqual(heartbeat["water_temp_c"], 25.0)

    def test_bottle_base_identity_and_water(self) -> None:
        profile = get_profile("bottle-base-c3")
        self.assertEqual(profile.chip, "esp32c3")
        self.assertTrue(profile.has_water)
        heartbeat = build_heartbeat(
            device_id="sim-base-01",
            profile=profile,
            firmware="1.0.0",
            telemetry=Telemetry(tds_ppm=222, water_temp_c=26.5),
            rssi_dbm=-50,
            uptime_s=3,
            free_heap_bytes=1000,
            ip="127.0.0.1",
            ssid="sim-wifi",
        )
        self.assertEqual(heartbeat["tds_ppm"], 222)
        self.assertEqual(heartbeat["water_temp_c"], 26.5)
        self.assertNotIn("weight_g", heartbeat)
        lab = build_lab_telemetry(
            device_id="sim-base-01",
            profile=profile,
            telemetry=Telemetry(turbidity_ntu=0.4),
        )
        self.assertEqual(lab["readings"]["turbidity_ntu"], 0.4)
        self.assertNotIn("weight_g", lab["readings"])

    def test_unknown_model_fallback(self) -> None:
        profile = get_profile("mystery-board")
        self.assertEqual(profile.chip, "unknown")
        self.assertFalse(profile.has_weight)
        self.assertFalse(profile.has_water)


if __name__ == "__main__":
    unittest.main()
