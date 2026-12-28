"""Cross-platform regression tests for tools/provision.

Run from tools/provision:
    python -m unittest discover -s tests -v
"""

from __future__ import annotations

import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import common  # noqa: E402
import flash_device  # noqa: E402


def manifest_for(project: Path, artifacts: dict[str, str] | None = None) -> dict:
    return {
        "model": "camera-v1",
        "chip": "esp32s3",
        "project_dir": str(project),
        "pio_env": "camera-v1",
        "build_cmd": ["bash", "build.sh"],
        "artifacts": artifacts or {},
        "offsets": {},
        "nvs": {"size": "0x5000"},
    }


class WindowsCompatTests(unittest.TestCase):
    def test_artifact_paths_remaps_boot_app0_to_platformio_core_dir(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            project = base / "project"
            project.mkdir()
            core = base / "core"
            boot_app0 = core / "packages" / "framework-arduinoespressif32" / "tools" / "partitions" / "boot_app0.bin"
            boot_app0.parent.mkdir(parents=True)
            boot_app0.write_bytes(b"boot")
            fake_home = base / "home"
            fake_home.mkdir()
            manifest = manifest_for(
                project,
                {
                    "app": ".pio/build/camera-v1/firmware.bin",
                    "boot_app0": "~/.platformio/packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin",
                },
            )
            env = {
                "PLATFORMIO_CORE_DIR": str(core),
                "HOME": str(fake_home),
                "USERPROFILE": str(fake_home),
            }
            with mock.patch.dict(os.environ, env, clear=False):
                paths = common.artifact_paths(manifest)
            self.assertEqual(paths["boot_app0"], boot_app0)
            self.assertEqual(paths["app"], project / ".pio/build/camera-v1/firmware.bin")

    def test_artifact_paths_finds_versioned_framework_package(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            project = base / "project"
            project.mkdir()
            core = base / "core"
            boot_app0 = core / "packages" / "framework-arduinoespressif32@3.3.0" / "tools" / "partitions" / "boot_app0.bin"
            boot_app0.parent.mkdir(parents=True)
            boot_app0.write_bytes(b"boot")
            fake_home = base / "home"
            fake_home.mkdir()
            manifest = manifest_for(
                project,
                {
                    "boot_app0": "~/.platformio/packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin",
                },
            )
            env = {
                "PLATFORMIO_CORE_DIR": str(core),
                "HOME": str(fake_home),
                "USERPROFILE": str(fake_home),
            }
            with mock.patch.dict(os.environ, env, clear=False):
                paths = common.artifact_paths(manifest)
            self.assertEqual(paths["boot_app0"], boot_app0)

    def test_pio_command_and_windows_build_copy_sketch(self):
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp)
            sketch = project / "sketch.ino"
            sketch.write_text("void setup() {}\nvoid loop() {}\n", encoding="utf-8")
            main_cpp = project / "src" / "main.cpp"
            main_cpp.parent.mkdir()
            main_cpp.write_text("old", encoding="utf-8")
            app = project / ".pio" / "build" / "camera-v1" / "firmware.bin"
            app.parent.mkdir(parents=True)
            app.write_bytes(b"firmware")
            manifest = manifest_for(project, {"app": ".pio/build/camera-v1/firmware.bin"})
            calls: list[tuple[list[str], Path]] = []

            def fake_run(cmd, cwd=None, **kwargs):
                calls.append((cmd, cwd))
                return mock.Mock(returncode=0)

            with mock.patch.object(common, "_use_native_pio_build", return_value=True):
                with mock.patch.object(common, "pio_cmd", return_value=["pio.exe"]):
                    with mock.patch.object(common.subprocess, "run", side_effect=fake_run):
                        common.build_firmware(manifest)

            self.assertEqual(main_cpp.read_text(encoding="utf-8"), sketch.read_text(encoding="utf-8"))
            self.assertEqual(calls, [(["pio.exe", "run", "-e", "camera-v1"], project)])

    def test_nvs_generator_falls_back_to_python_module(self):
        if importlib.util.find_spec("esp_idf_nvs_partition_gen") is None:
            self.skipTest("esp-idf-nvs-partition-gen not installed")
        with mock.patch.dict(os.environ, {"NVS_PARTITION_GEN": ""}, clear=False):
            with mock.patch.object(common.shutil, "which", return_value=None):
                cmd = common._nvs_generator_cmd()
        self.assertEqual(cmd, [sys.executable, "-m", "esp_idf_nvs_partition_gen"])

    def test_nvs_generator_override_still_wins(self):
        with mock.patch.dict(os.environ, {"NVS_PARTITION_GEN": "my-nvs-gen --strict"}, clear=False):
            self.assertEqual(common._nvs_generator_cmd(), ["my-nvs-gen", "--strict"])

    def test_generate_nvs_image_has_expected_size(self):
        if importlib.util.find_spec("esp_idf_nvs_partition_gen") is None:
            self.skipTest("esp-idf-nvs-partition-gen not installed")
        identity = common.Identity(
            task_id=None,
            device_id="dev-test-01",
            model="camera-v1",
            mqtt_username="dev-test-01",
            mqtt_password="test-mqtt-password",
            mqtt_uri="mqtt://127.0.0.1:1883",
            api_base="http://127.0.0.1:8080",
            activation_token="test-activation-token",
            wifi_ssid="test-ssid",
            wifi_pass="test-wifi-password",
        )
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "nvs.bin"
            with mock.patch.object(
                common,
                "_nvs_generator_cmd",
                return_value=[sys.executable, "-m", "esp_idf_nvs_partition_gen"],
            ):
                common.generate_nvs_image(identity, {"nvs": {"size": "0x5000"}}, out)
            self.assertEqual(out.stat().st_size, 0x5000)

    def test_resolve_port_explicit_single_and_ambiguous(self):
        self.assertEqual(common.resolve_port("COM7"), "COM7")
        with mock.patch.object(common, "list_serial_ports", return_value=["COM7"]):
            self.assertEqual(common.resolve_port(None), "COM7")
        with mock.patch.object(common, "list_serial_ports", return_value=["COM7", "COM8"]):
            with self.assertRaises(common.ToolError) as ctx:
                common.resolve_port(None)
            self.assertIn("COM7", str(ctx.exception))
            self.assertIn("COM8", str(ctx.exception))
        with mock.patch.object(common, "list_serial_ports", return_value=[]):
            with self.assertRaises(common.ToolError):
                common.resolve_port(None)

    def test_split_command_keeps_existing_path_with_spaces(self):
        with tempfile.TemporaryDirectory(prefix="sb tool ") as tmp:
            tool = Path(tmp) / "my tool.exe"
            tool.write_bytes(b"")
            self.assertEqual(common.split_command(str(tool)), [str(tool)])

    def test_task_file_accepts_utf8_bom_and_saves_utf8(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            task = base / "task-with-bom.json"
            payload = {
                "task_id": "task-bom",
                "identity": {
                    "device_id": "dev-bom-01",
                    "model": "camera-v1",
                    "name": "测试水杯",
                    "mqtt_password": "dummy-password",
                    "activation_token": "dummy-token",
                },
            }
            task.write_bytes(
                b"\xef\xbb\xbf" + json.dumps(payload, ensure_ascii=False).encode("utf-8")
            )
            identity, _raw = common.load_task_file(str(task))
            self.assertEqual(identity.device_id, "dev-bom-01")

            saved = base / "saved.json"
            common.save_task_file(str(saved), "task-bom", payload["identity"])
            raw_bytes = saved.read_bytes()
            self.assertFalse(raw_bytes.startswith(b"\xef\xbb\xbf"))
            saved_data = json.loads(raw_bytes.decode("utf-8"))
            self.assertEqual(saved_data["identity"]["name"], "测试水杯")

    def test_manifest_reads_utf8_chinese_description(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            project = base / "project"
            project.mkdir()
            manifest = manifest_for(project, {"app": ".pio/build/camera-v1/firmware.bin"})
            manifest["description"] = "独立摄像头板（中文说明）"
            path = base / "manifest-bom.json"
            path.write_bytes(
                b"\xef\xbb\xbf" + json.dumps(manifest, ensure_ascii=False).encode("utf-8")
            )
            loaded = common.load_manifest(str(path))
            self.assertEqual(loaded["description"], "独立摄像头板（中文说明）")

    def test_three_hardware_variants_have_manifests_and_pio_env(self):
        expected = {
            "smart-bottle-s3": "摄像头",
            "bottle-v2": "不带摄像头",
            "camera-v1": "独立摄像头",
        }
        for model, label_part in expected.items():
            manifest = common.load_manifest(model)
            self.assertEqual(manifest["model"], model)
            self.assertEqual(manifest["pio_env"], model)
            self.assertIn(label_part, manifest["hardware_label"])
        self.assertEqual(
            common.load_manifest("bottle-v2").get("esptool_before"), "default-reset"
        )

    def test_flash_device_requires_manual_hardware_confirmation(self):
        identity = common.Identity(task_id=None, device_id="dev-confirm-01", model="bottle-v2")
        manifest = {"model": "bottle-v2", "hardware_label": "不带摄像头的新主控板（bottle-v2）"}
        args = type("Args", (), {"dry_run": False, "yes": False})()
        with mock.patch.object(flash_device.sys.stdin, "isatty", return_value=True):
            with mock.patch("builtins.input", return_value="n"):
                with self.assertRaises(common.ToolError):
                    flash_device.confirm_hardware(identity, manifest, args)
            with mock.patch("builtins.input", return_value="y"):
                self.assertIsNone(flash_device.confirm_hardware(identity, manifest, args))
        args_yes = type("Args", (), {"dry_run": False, "yes": True})()
        with mock.patch.object(flash_device.sys.stdin, "isatty", return_value=True):
            with mock.patch("builtins.input") as prompt:
                flash_device.confirm_hardware(identity, manifest, args_yes)
                prompt.assert_not_called()

    def test_verify_flash_uses_same_reset_entry(self):
        manifest = {
            "model": "bottle-v2",
            "chip": "esp32s3",
            "flash": {"baud": 460800, "mode": "dio", "freq": "80m", "size": "16MB"},
            "offsets": {"nvs": "0x9000", "app": "0x10000"},
        }
        with mock.patch.object(common, "esptool_cmd", return_value=["esptool"]):
            with mock.patch.object(common, "_run") as run:
                common.verify_flash(
                    "COM9",
                    manifest,
                    artifacts={},
                    nvs_image=Path("nvs.bin"),
                    mode="nvs",
                    before="default-reset",
                )
        cmd = run.call_args.args[0]
        self.assertIn("verify-flash", cmd)
        self.assertEqual(cmd[cmd.index("--before") + 1], "default-reset")


if __name__ == "__main__":
    unittest.main()
