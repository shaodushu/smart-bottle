#!/usr/bin/env python3
"""End-to-end OTA smoke test against a running backend + Mosquitto + simulator.

Prerequisites:
  - backend on API_BASE (default http://127.0.0.1:8080)
  - Mosquitto on MQTT_HOST/MQTT_PORT with the device account
  - MQTT_DEVICE_PASSWORD in the environment
  - tools/device_sim dependencies installed (`cd tools/device_sim && uv sync`)

It uploads simulator-only firmware (ESP magic + dummy bytes), simulates a device,
creates a deployment, asserts progress reaches success, then verifies the
offline-device pending-task path by stopping the simulator and reconnecting it.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import httpx

ROOT = Path(__file__).resolve().parents[1]
SIM_DIR = ROOT / "tools" / "device_sim"


def log(message: str) -> None:
    print(f"[e2e] {message}", flush=True)


def firmware_bytes(version: str, size: int = 8192) -> bytes:
    header = b"\xe9ESP32-E2E\x00" + version.encode()
    return header + b"\x00" * (size - len(header))


class AdminClient:
    def __init__(self, base_url: str, email: str, code: str, origin: str) -> None:
        self.client = httpx.Client(base_url=base_url, timeout=30.0)
        self.origin = origin
        self.csrf = ""
        response = self.client.post(
            "/api/v1/admin/auth/login",
            json={"email": email, "code": code},
            headers={"Origin": origin},
        )
        response.raise_for_status()
        self.csrf = response.json()["csrf_token"]

    def headers(self) -> dict[str, str]:
        return {"Origin": self.origin, "X-CSRF-Token": self.csrf}

    def upload(
        self,
        version: str,
        notes: str = "e2e",
        *,
        model: str = "desk-dock-s3",
    ) -> dict:
        content = firmware_bytes(version)
        response = self.client.post(
            "/api/v1/admin/firmwares",
            files={"file": (f"e2e-{version}.bin", content)},
            data={"model": model, "version": version, "notes": notes},
            headers=self.headers(),
        )
        if response.status_code == 409:
            log(f"firmware {version} already exists, reusing")
            releases = self.client.get("/api/v1/admin/firmwares", params={"q": version}).json()
            return releases["items"][0]
        response.raise_for_status()
        release = response.json()
        assert release["sha256"] == hashlib.sha256(content).hexdigest()
        return release

    def create_deployment(self, firmware_id: str, device_ids: list[str]) -> str:
        response = self.client.post(
            "/api/v1/admin/deployments",
            json={
                "firmware_id": firmware_id,
                "target_type": "devices",
                "device_ids": device_ids,
                "exclude_current_version": False,
            },
            headers=self.headers(),
        )
        response.raise_for_status()
        return response.json()["deployment"]["id"]

    def deployment(self, deployment_id: str) -> dict:
        response = self.client.get(f"/api/v1/admin/deployments/{deployment_id}")
        response.raise_for_status()
        return response.json()

    def device(self, device_id: str) -> dict | None:
        response = self.client.get(f"/api/v1/admin/devices/{device_id}")
        if response.status_code == 404:
            return None
        response.raise_for_status()
        return response.json()

    def wait_device(self, device_id: str, *, online: bool, timeout: float = 40.0) -> dict:
        deadline = time.time() + timeout
        while time.time() < deadline:
            device = self.device(device_id)
            if device is not None and device["online"] is online:
                return device
            time.sleep(1)
        raise AssertionError(f"device {device_id} did not become online={online}")

    def wait_deployment(self, deployment_id: str, statuses: set[str], timeout: float = 70.0) -> dict:
        deadline = time.time() + timeout
        while time.time() < deadline:
            deployment = self.deployment(deployment_id)
            if deployment["status"] in statuses:
                return deployment
            time.sleep(1)
        raise AssertionError(
            f"deployment {deployment_id} did not reach {statuses}: {deployment}"
        )


def start_simulator(
    *,
    device_id: str,
    firmware: str,
    mqtt_host: str,
    mqtt_port: int,
    mqtt_transport: str = "tcp",
    mqtt_ws_path: str = "/mqtt",
    password_env: str,
    download_base_url: str,
    fail_mode: str = "none",
    exit_after_upgrade: bool = True,
    model: str = "desk-dock-s3",
) -> subprocess.Popen:
    env = os.environ.copy()
    env.pop("VIRTUAL_ENV", None)
    if not env.get(password_env):
        raise SystemExit(f"{password_env} is required")
    command = [
        "uv",
        "run",
        "sb-sim",
        "run",
        "--device-id",
        device_id,
        "--model",
        model,
        "--firmware",
        firmware,
        "--mqtt-host",
        mqtt_host,
        "--mqtt-port",
        str(mqtt_port),
        "--mqtt-username",
        "device",
        "--mqtt-transport",
        mqtt_transport,
        "--mqtt-ws-path",
        mqtt_ws_path,
        "--heartbeat-interval",
        "3",
        "--download-base-url",
        download_base_url,
        "--ota-fail-mode",
        fail_mode,
    ]
    if exit_after_upgrade:
        command.append("--exit-after-upgrade")
    log("starting simulator: " + " ".join(command))
    return subprocess.Popen(command, cwd=SIM_DIR, env=env)


def stop_simulator(process: subprocess.Popen | None) -> None:
    if process is None:
        return
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)


def finish_simulator(process: subprocess.Popen | None) -> None:
    """Let the simulator exit gracefully after a successful upgrade, then clean up."""
    if process is None:
        return
    try:
        process.wait(timeout=20)
    except subprocess.TimeoutExpired:
        pass
    stop_simulator(process)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--api-base", default=os.getenv("E2E_API_BASE", "http://127.0.0.1:8080"))
    parser.add_argument("--origin", default=os.getenv("E2E_ORIGIN", "http://localhost:3000"))
    parser.add_argument("--admin-email", default=os.getenv("ADMIN_EMAIL", ""))
    parser.add_argument("--admin-code", default=os.getenv("ADMIN_CODE", ""))
    parser.add_argument("--send-code", action="store_true", help="only request an admin login code")
    parser.add_argument("--device-id", default=None)
    parser.add_argument("--model", default="desk-dock-s3")
    parser.add_argument("--mqtt-host", default=os.getenv("MQTT_HOST", "127.0.0.1"))
    parser.add_argument("--mqtt-port", type=int, default=int(os.getenv("MQTT_PORT", "1883")))
    parser.add_argument(
        "--mqtt-transport",
        choices=["tcp", "websockets"],
        default="tcp",
        help="websockets 时通常配 --mqtt-port 8080 --mqtt-ws-path /mqtt",
    )
    parser.add_argument("--mqtt-ws-path", default="/mqtt")
    parser.add_argument("--password-env", default="MQTT_DEVICE_PASSWORD")
    parser.add_argument("--download-base-url", default=os.getenv("E2E_DOWNLOAD_BASE", "http://127.0.0.1:8080"))
    parser.add_argument("--full", action="store_true", help="also test failure + retry")
    args = parser.parse_args()
    if not args.device_id:
        args.device_id = (
            "sim-base-01" if args.model == "bottle-base-c3" else "sim-dock-01"
        )
    if args.send_code:
        if not args.admin_email:
            raise SystemExit("--admin-email (or ADMIN_EMAIL) is required")
        http = httpx.Client(base_url=args.api_base, timeout=30.0)
        requested = http.post(
            "/api/v1/admin/auth/email-code",
            json={"email": args.admin_email},
            headers={"Origin": args.origin},
        )
        requested.raise_for_status()
        log(f"admin login code sent to {args.admin_email}; pass it via --admin-code")
        return 0
    if not args.admin_email:
        raise SystemExit("--admin-email (or ADMIN_EMAIL) is required")
    if not args.admin_code:
        raise SystemExit("--admin-code (or ADMIN_CODE) is required")

    admin = AdminClient(args.api_base, args.admin_email, args.admin_code, args.origin)
    log("admin login ok")

    sim = None
    try:
        fw_110 = admin.upload("1.1.0", model=args.model)
        log(f"uploaded firmware 1.1.0 ({fw_110['sha256'][:12]}…)")

        sim = start_simulator(
            device_id=args.device_id,
            firmware="1.0.0",
            mqtt_host=args.mqtt_host,
            mqtt_port=args.mqtt_port,
            mqtt_transport=args.mqtt_transport,
            mqtt_ws_path=args.mqtt_ws_path,
            password_env=args.password_env,
            download_base_url=args.download_base_url,
            model=args.model,
        )
        device = admin.wait_device(args.device_id, online=True)
        assert device["fw_version"] == "1.0.0", device
        log(f"device online: fw={device['fw_version']} rssi={device['rssi_dbm']}")

        deployment_id = admin.create_deployment(fw_110["id"], [args.device_id])
        deployment = admin.wait_deployment(deployment_id, {"success", "partial", "failed"})
        assert deployment["status"] == "success", json.dumps(deployment, ensure_ascii=False)
        device = admin.device(args.device_id)
        assert device is not None and device["fw_version"] == "1.1.0", device
        log("online OTA success, device reports 1.1.0")

        finish_simulator(sim)
        sim = None
        device = admin.wait_device(args.device_id, online=False)
        log(f"device offline: reason={device['offline_reason']}")

        fw_120 = admin.upload("1.2.0", model=args.model)
        deployment_id = admin.create_deployment(fw_120["id"], [args.device_id])
        pending = admin.deployment(deployment_id)
        assert pending["pending_count"] == 1, pending
        log("deployment created while device offline; task is pending")

        sim = start_simulator(
            device_id=args.device_id,
            firmware="1.1.0",
            mqtt_host=args.mqtt_host,
            mqtt_port=args.mqtt_port,
            mqtt_transport=args.mqtt_transport,
            mqtt_ws_path=args.mqtt_ws_path,
            password_env=args.password_env,
            download_base_url=args.download_base_url,
            model=args.model,
        )
        admin.wait_device(args.device_id, online=True)
        deployment = admin.wait_deployment(deployment_id, {"success", "partial", "failed"})
        assert deployment["status"] == "success", json.dumps(deployment, ensure_ascii=False)
        device = admin.device(args.device_id)
        assert device is not None and device["fw_version"] == "1.2.0", device
        log("offline-created deployment delivered after reconnect; device reports 1.2.0")
        finish_simulator(sim)
        sim = None

        if args.full:
            fw_130 = admin.upload("1.3.0", model=args.model)
            sim = start_simulator(
                device_id=args.device_id,
                firmware="1.2.0",
                mqtt_host=args.mqtt_host,
                mqtt_port=args.mqtt_port,
                mqtt_transport=args.mqtt_transport,
                mqtt_ws_path=args.mqtt_ws_path,
                password_env=args.password_env,
                download_base_url=args.download_base_url,
                model=args.model,
                fail_mode="sha256",
            )
            admin.wait_device(args.device_id, online=True)
            deployment_id = admin.create_deployment(fw_130["id"], [args.device_id])
            failed = admin.wait_deployment(deployment_id, {"failed", "partial", "success"})
            assert failed["status"] == "failed", json.dumps(failed, ensure_ascii=False)
            log("sha256 failure reported as failed")
            stop_simulator(sim)
            sim = None

            response = admin.client.post(
                f"/api/v1/admin/deployments/{deployment_id}/retry",
                json={},
                headers=admin.headers(),
            )
            response.raise_for_status()
            log("retry requested")
            sim = start_simulator(
                device_id=args.device_id,
                firmware="1.2.0",
                mqtt_host=args.mqtt_host,
                mqtt_port=args.mqtt_port,
                mqtt_transport=args.mqtt_transport,
                mqtt_ws_path=args.mqtt_ws_path,
                password_env=args.password_env,
                download_base_url=args.download_base_url,
                model=args.model,
            )
            admin.wait_device(args.device_id, online=True)
            deployment = admin.wait_deployment(deployment_id, {"success", "partial", "failed"})
            assert deployment["status"] == "success", json.dumps(deployment, ensure_ascii=False)
            device = admin.device(args.device_id)
            assert device is not None and device["fw_version"] == "1.3.0", device
            log("retry succeeded, device reports 1.3.0")

        log("E2E PASSED")
        return 0
    finally:
        stop_simulator(sim)


if __name__ == "__main__":
    sys.exit(main())
