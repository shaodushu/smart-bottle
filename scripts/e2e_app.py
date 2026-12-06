#!/usr/bin/env python3
"""End-to-end app data smoke test.

Prerequisites:
  - backend + Mosquitto running (lab.sh up or cloud)
  - APP_API_TOKEN and admin credentials in the environment
  - MQTT_DEVICE_PASSWORD in the environment
  - tools/device_sim dependencies installed (uv sync)

It starts a demo-events simulator, waits for it to appear in the app API,
updates settings, exercises measure/posture commands, waits for drink/posture
events and the reminder scheduler, then checks the admin device business view.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path

import httpx

ROOT = Path(__file__).resolve().parents[1]
SIM_DIR = ROOT / "tools" / "device_sim"


def log(message: str) -> None:
    print(f"[e2e-app] {message}", flush=True)


class AdminClient:
    def __init__(self, base_url: str, username: str, password: str) -> None:
        self.client = httpx.Client(base_url=base_url, timeout=30.0)
        response = self.client.post(
            "/api/v1/admin/auth/login",
            json={"username": username, "password": password},
            headers={"Origin": base_url},
        )
        response.raise_for_status()
        self.csrf = response.json()["csrf_token"]

    def device(self, device_id: str) -> dict:
        response = self.client.get(f"/api/v1/admin/devices/{device_id}")
        response.raise_for_status()
        return response.json()


class AppClient:
    def __init__(self, base_url: str, token: str) -> None:
        self.client = httpx.Client(
            base_url=base_url,
            timeout=30.0,
            headers={"Authorization": f"Bearer {token}"},
        )

    def get(self, path: str, **params) -> httpx.Response:
        return self.client.get(path, params=params)

    def post(self, path: str, body: dict) -> httpx.Response:
        return self.client.post(path, json=body)

    def put(self, path: str, body: dict) -> httpx.Response:
        return self.client.put(path, json=body)


def wait_for(predicate, timeout: float, interval: float = 1.0, label: str = "condition"):
    deadline = time.monotonic() + timeout
    last_error: Exception | None = None
    while time.monotonic() < deadline:
        try:
            result = predicate()
            if result:
                return result
        except Exception as exc:  # noqa: BLE001
            last_error = exc
        time.sleep(interval)
    suffix = f" (last error: {last_error})" if last_error else ""
    raise SystemExit(f"timeout waiting for {label}{suffix}")


def start_sim(args: argparse.Namespace) -> subprocess.Popen:
    password = os.environ.get(args.mqtt_password_env, "")
    if not password:
        raise SystemExit(f"缺少设备密码环境变量 {args.mqtt_password_env}")
    command = [
        "uv",
        "run",
        "sb-sim",
        "run",
        "--device-id",
        args.device_id,
        "--model",
        "desk-dock-s3",
        "--firmware",
        "1.0.0",
        "--mqtt-host",
        args.mqtt_host,
        "--mqtt-port",
        str(args.mqtt_port),
        "--mqtt-username",
        args.mqtt_username,
        "--heartbeat-interval",
        "2",
        "--demo-events",
        "--drink-interval",
        "3",
        "--posture-interval",
        "4",
        "--command-delay",
        "0.2",
    ]
    if args.mqtt_transport == "websockets":
        command += ["--mqtt-transport", "websockets", "--mqtt-ws-path", args.mqtt_ws_path]
    env = os.environ.copy()
    env[args.mqtt_password_env] = password
    log(f"starting simulator {args.device_id}")
    return subprocess.Popen(
        command,
        cwd=SIM_DIR,
        env=env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.STDOUT,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="App data E2E")
    parser.add_argument("--api-base", default="http://127.0.0.1:8080")
    parser.add_argument("--app-token", default=os.environ.get("APP_API_TOKEN", ""))
    parser.add_argument("--admin-username", default=os.environ.get("ADMIN_USERNAME", "admin"))
    parser.add_argument("--admin-password", default=os.environ.get("ADMIN_PASSWORD", ""))
    parser.add_argument("--device-id", default="e2e-app-01")
    parser.add_argument("--mqtt-host", default=os.environ.get("MQTT_HOST", "127.0.0.1"))
    parser.add_argument("--mqtt-port", type=int, default=int(os.environ.get("MQTT_PORT", "1883")))
    parser.add_argument("--mqtt-username", default=os.environ.get("MQTT_DEVICE_USER", "device"))
    parser.add_argument(
        "--mqtt-password-env", default="MQTT_DEVICE_PASSWORD"
    )
    parser.add_argument("--mqtt-transport", choices=["tcp", "websockets"], default="tcp")
    parser.add_argument("--mqtt-ws-path", default="/mqtt")
    parser.add_argument("--skip-sim", action="store_true")
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()

    if not args.app_token:
        raise SystemExit("缺少 APP_API_TOKEN（--app-token 或环境变量）")
    if not args.admin_password and not args.skip_sim:
        log("未提供 ADMIN_PASSWORD，跳过管理端校验")
    app = AppClient(args.api_base, args.app_token)
    sim: subprocess.Popen | None = None
    try:
        if not args.skip_sim:
            sim = start_sim(args)

        def online() -> dict | None:
            response = app.get(f"/api/v1/app/devices/{args.device_id}")
            if response.status_code == 200 and response.json().get("online"):
                return response.json()
            return None

        wait_for(online, args.timeout, label="device online")
        log("device online")

        settings = app.put(
            "/api/v1/app/settings",
            {
                "device_id": args.device_id,
                "settings": {
                    "demo_mode": True,
                    "drink_windows": [{"start": 0, "end": 1440}],
                    "posture_windows": [{"start": 0, "end": 1440}],
                },
            },
        )
        settings.raise_for_status()
        log("settings updated")

        measured = app.post(
            "/api/v1/app/water/measure",
            {"device_id": args.device_id, "low": 300, "high": 500},
        )
        measured.raise_for_status()
        reading = measured.json()
        assert "ppm" in reading and reading["grade"] in {"good", "medium", "bad"}
        log(f"measure_water -> {reading['ppm']} ppm / {reading['grade']}")

        def posture_record() -> dict | None:
            response = app.post(
                "/api/v1/app/posture/check", {"device_id": args.device_id}
            )
            response.raise_for_status()
            return response.json().get("record")

        record = posture_record()
        for _ in range(3):
            if record:
                break
            record = posture_record()
        assert record is not None, "posture_check kept returning no person"
        log(f"posture_check -> {record['result']} / {record['score']}")

        def bootstrap_data() -> dict | None:
            response = app.get("/api/v1/app/bootstrap", device_id=args.device_id)
            response.raise_for_status()
            body = response.json()
            drank = sum(
                1
                for day in body["drink_days"]
                for event in day["events"]
                if event["type"] == "drank"
            )
            if drank and body["posture_today"]["records"]:
                return body
            return None

        body = wait_for(bootstrap_data, args.timeout, label="drink/posture data")
        log(
            f"bootstrap: drink_days={len(body['drink_days'])} "
            f"posture={len(body['posture_today']['records'])} "
            f"water={len(body['water_readings'])}"
        )

        def reminder_count() -> int | None:
            response = app.get("/api/v1/app/reminders", device_id=args.device_id)
            response.raise_for_status()
            count = response.json()["today_count"]
            return count if count > 0 else None

        count = wait_for(
            reminder_count, max(args.timeout, 90.0), label="reminder scheduler"
        )
        log(f"reminders -> {count}")

        if args.admin_password:
            admin = AdminClient(
                args.api_base, args.admin_username, args.admin_password
            )
            detail = admin.device(args.device_id)
            business = detail["business"]
            assert business["drink_count_today"] > 0
            assert business["posture_checks_today"] > 0
            assert business["last_water_ppm"] is not None
            log(
                f"admin business: drink={business['drink_count_today']} "
                f"posture={business['posture_checks_today']} "
                f"reminder={business['reminder_count_today']}"
            )

        log("PASSED")
        return 0
    finally:
        if sim is not None:
            sim.terminate()
            try:
                sim.wait(timeout=5)
            except subprocess.TimeoutExpired:
                sim.kill()


if __name__ == "__main__":
    sys.exit(main())
