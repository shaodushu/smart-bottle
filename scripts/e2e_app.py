#!/usr/bin/env python3
"""End-to-end app data smoke test (account based).

Prerequisites:
  - backend + Mosquitto running (lab.sh up or cloud)
  - admin credentials in the environment
  - MQTT_DEVICE_PASSWORD in the environment
  - tools/device_sim dependencies installed (uv sync)

Flow:
  1. log in with an app account (auto-registers when it does not exist; the
     registration code is mailed or logged server-side, pass it via
     --email-code / APP_EMAIL_CODE);
  2. start the demo simulator, read the device's bind code from the admin API
     and bind it to the account;
  3. exercise settings, measure/posture commands, drink/posture data, the
     reminder scheduler and the admin business view;
  4. subscribe to the per-user MQTT state topic with the credentials returned
     by the login response.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import urlparse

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

    def try_device(self, device_id: str) -> dict | None:
        response = self.client.get(f"/api/v1/admin/devices/{device_id}")
        if response.status_code == 404:
            return None
        response.raise_for_status()
        return response.json()

    def rotate_bind_code(self, device_id: str) -> str:
        response = self.client.post(
            f"/api/v1/admin/devices/{device_id}/bind-code",
            headers={"Origin": self.client.base_url, "X-CSRF-Token": self.csrf},
        )
        response.raise_for_status()
        return response.json()["bind_code"]


class AppClient:
    def __init__(self, base_url: str, token: str) -> None:
        self.client = httpx.Client(
            base_url=base_url,
            timeout=30.0,
            headers={"Authorization": f"Bearer {token}"},
        )

    def get(self, path: str, **params) -> httpx.Response:
        return self.client.get(path, params=params)

    def post(self, path: str, body: dict | None = None) -> httpx.Response:
        return self.client.post(path, json=body)

    def put(self, path: str, body: dict) -> httpx.Response:
        return self.client.put(path, json=body)

    def delete(self, path: str) -> httpx.Response:
        return self.client.delete(path)


def app_login_or_register(args: argparse.Namespace, http: httpx.Client) -> dict:
    login = http.post(
        "/api/v1/app/auth/login",
        json={"email": args.email, "password": args.password},
    )
    if login.status_code == 200:
        log(f"logged in as {args.email}")
        return login.json()
    if login.status_code == 403:
        raise SystemExit("账号已被禁用，请先在管理端启用")
    if login.status_code != 401:
        raise SystemExit(f"登录失败: {login.status_code} {login.text}")

    code_response = http.post(
        "/api/v1/app/auth/email-code",
        json={"email": args.email, "purpose": "register"},
    )
    if code_response.status_code == 409:
        raise SystemExit("邮箱已注册但密码不正确，请修正 --password")
    code = args.email_code or os.environ.get("APP_EMAIL_CODE", "")
    if code_response.status_code == 429:
        # A code was requested moments ago (60s cooldown); if one was supplied
        # on the command line it is still the valid one.
        if code:
            log("验证码请求被频控，使用 --email-code 提供的验证码继续")
        else:
            raise SystemExit("验证码请求过于频繁，稍后再试")
    else:
        code_response.raise_for_status()
        if not code:
            raise SystemExit(
                "账号不存在，已请求注册验证码；用 --email-code 传入验证码"
                "（未配置 SMTP 时见后端日志 `验证码仅写日志`）"
            )
    registered = http.post(
        "/api/v1/app/auth/register",
        json={
            "email": args.email,
            "code": code,
            "password": args.password,
            "display_name": args.display_name,
        },
    )
    if registered.status_code == 422:
        raise SystemExit("验证码无效或已过期")
    registered.raise_for_status()
    log(f"registered {args.email}")
    return registered.json()


def ensure_binding(
    app: AppClient, admin: AdminClient | None, args: argparse.Namespace
) -> bool:
    listed = app.get("/api/v1/app/devices")
    listed.raise_for_status()
    if any(item["id"] == args.device_id for item in listed.json()):
        log(f"{args.device_id} already bound")
        return False

    if admin is None:
        raise SystemExit("设备未绑定，且未提供管理员口令，无法获取绑定码")
    detail = wait_for(
        lambda: admin.try_device(args.device_id), args.timeout, label="device registered"
    )
    bind_code = detail.get("bind_code")
    if not bind_code:
        bind_code = admin.rotate_bind_code(args.device_id)

    response = app.post(
        "/api/v1/app/devices/bind",
        {"device_id": args.device_id, "bind_code": bind_code},
    )
    if response.status_code == 409:
        raise SystemExit("设备已被其他账号绑定，请先在管理端解绑")
    response.raise_for_status()
    log(f"bound {args.device_id}")
    return True


def check_mqtt_state(creds: dict, device_id: str, timeout: float) -> None:
    try:
        import aiomqtt
    except ImportError:
        log("未安装 aiomqtt，跳过 MQTT 状态订阅检查")
        return

    parsed = urlparse(creds["url"])
    topic = f"{creds['topic_prefix']}/{device_id}/state"

    async def run() -> None:
        import asyncio

        kwargs: dict = {
            "hostname": parsed.hostname or "127.0.0.1",
            "port": parsed.port or 8080,
            "username": creds["username"],
            "password": creds["password"],
            "identifier": f"e2e-app-{int(time.time())}",
        }
        if parsed.scheme in {"ws", "wss"}:
            kwargs["transport"] = "websockets"
            kwargs["websocket_path"] = parsed.path or "/mqtt"
        async with aiomqtt.Client(**kwargs) as client:
            await client.subscribe(topic, qos=1)
            async with asyncio.timeout(timeout):
                async for message in client.messages:
                    if str(message.topic) == topic and message.payload:
                        log(f"mqtt state received on {topic}")
                        return
                raise SystemExit("MQTT 未收到 state 消息")

    import asyncio

    try:
        asyncio.run(run())
    except TimeoutError as exc:
        raise SystemExit(f"MQTT 等待 {topic} 超时") from exc
    except Exception as exc:  # noqa: BLE001
        raise SystemExit(f"MQTT 订阅失败: {type(exc).__name__}: {exc}") from exc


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
    parser = argparse.ArgumentParser(description="App data E2E (account based)")
    parser.add_argument("--api-base", default="http://127.0.0.1:8080")
    parser.add_argument("--email", default=os.environ.get("APP_EMAIL", "e2e-app@test.dev"))
    parser.add_argument("--password", default=os.environ.get("APP_PASSWORD", ""))
    parser.add_argument("--display-name", default=os.environ.get("APP_DISPLAY_NAME", "E2E"))
    parser.add_argument("--email-code", default=os.environ.get("APP_EMAIL_CODE", ""))
    parser.add_argument("--admin-username", default=os.environ.get("ADMIN_USERNAME", "admin"))
    parser.add_argument("--admin-password", default=os.environ.get("ADMIN_PASSWORD", ""))
    parser.add_argument("--device-id", default="e2e-app-01")
    parser.add_argument("--mqtt-host", default=os.environ.get("MQTT_HOST", "127.0.0.1"))
    parser.add_argument("--mqtt-port", type=int, default=int(os.environ.get("MQTT_PORT", "1883")))
    parser.add_argument("--mqtt-username", default=os.environ.get("MQTT_DEVICE_USER", "device"))
    parser.add_argument("--mqtt-password-env", default="MQTT_DEVICE_PASSWORD")
    parser.add_argument("--mqtt-transport", choices=["tcp", "websockets"], default="tcp")
    parser.add_argument("--mqtt-ws-path", default="/mqtt")
    parser.add_argument("--skip-sim", action="store_true")
    parser.add_argument("--skip-mqtt", action="store_true")
    parser.add_argument("--keep-binding", action="store_true")
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()

    if not args.password:
        raise SystemExit("缺少 --password（或 APP_PASSWORD 环境变量）")

    http = httpx.Client(base_url=args.api_base, timeout=30.0)
    auth = app_login_or_register(args, http)
    app = AppClient(args.api_base, auth["token"])
    creds = auth.get("mqtt")
    if creds:
        log(f"mqtt credentials: user={creds['username']} topic={creds['topic_prefix']}")
    else:
        log("服务端未返回 MQTT 凭证（mqtt 关闭或 dynsec 不可用），实时通道检查跳过")

    admin: AdminClient | None = None
    if args.admin_password:

        def admin_ready() -> AdminClient:
            return AdminClient(args.api_base, args.admin_username, args.admin_password)

        admin = wait_for(admin_ready, 10, label="admin login")

    sim: subprocess.Popen | None = None
    bound_here = False
    try:
        if not args.skip_sim:
            sim = start_sim(args)

        bound_here = ensure_binding(app, admin, args)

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

        if creds and not args.skip_mqtt:
            check_mqtt_state(creds, args.device_id, timeout=30.0)

        if admin is not None:
            detail = admin.device(args.device_id)
            business = detail["business"]
            assert business["drink_count_today"] > 0
            assert business["posture_checks_today"] > 0
            assert business["last_water_ppm"] is not None
            assert detail["owner"] and detail["owner"]["email"] == args.email
            log(
                f"admin business: drink={business['drink_count_today']} "
                f"posture={business['posture_checks_today']} "
                f"reminder={business['reminder_count_today']}"
            )

        log("PASSED")
        return 0
    finally:
        if bound_here and not args.keep_binding:
            response = app.delete(f"/api/v1/app/devices/{args.device_id}")
            if response.status_code == 204:
                log(f"unbound {args.device_id}")
        if sim is not None:
            sim.terminate()
            try:
                sim.wait(timeout=5)
            except subprocess.TimeoutExpired:
                sim.kill()


if __name__ == "__main__":
    sys.exit(main())
