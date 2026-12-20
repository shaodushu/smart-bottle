from __future__ import annotations

import json
from datetime import timedelta
from pathlib import Path
from uuid import uuid4

import httpx
import pytest
import pytest_asyncio
from sqlalchemy import select, update

from app.core.config import Settings
from app.core.security import generate_session_token, hash_session_token
from app.core.time import utcnow
from app.db.models import AppSession, AppUser, EmailCode, UserDevice
from app.main import create_app
from app.mqtt.handlers import MessageHandler

ADMIN_USER = "admin"
ADMIN_EMAIL = "admin@test.dev"
ORIGIN = "http://localhost:3000"
APP_USER_EMAIL = "owner@test.dev"
APP_USER_NAME = "王鱼"


class FakeDispatcher:
    def __init__(self) -> None:
        self.wakes = 0

    def wake(self) -> None:
        self.wakes += 1


class FakeMqtt:
    def __init__(self) -> None:
        self.is_connected = True
        self.published: list[tuple[str, dict, bool]] = []

    async def publish(self, topic: str, payload: dict, *, retain: bool = False) -> None:
        self.published.append((topic, payload, retain))

    async def clear_retained(self, topic: str) -> None:
        self.published.append((topic, None, True))


@pytest.fixture
def settings(tmp_path: Path) -> Settings:
    return Settings(
        admin_email=ADMIN_EMAIL,
        secret_key="test-secret-key",
        mqtt_enabled=False,
        device_auto_register=True,
        station_api_keys="test-station-key",
        enable_docs=False,
        database_url=f"sqlite+aiosqlite:///{tmp_path / 'test.db'}",
        firmware_dir=tmp_path / "firmware",
        public_base_url="http://test",
        download_token_ttl_seconds=1800,
    )


@pytest_asyncio.fixture
async def app(settings: Settings):
    application = create_app(settings)
    async with application.router.lifespan_context(application):
        yield application


@pytest_asyncio.fixture
async def client(app):
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as http:
        yield http


async def login(client: httpx.AsyncClient, email: str = ADMIN_EMAIL) -> str:
    """Request an admin login code and log in with it.

    Codes are read from `email_codes.code_plain` (test-only column); SMTP is
    disabled in tests, so send_code_email only logs.
    """
    app = client._transport.app  # type: ignore[attr-defined]
    # Skip the 60s send cooldown so one test may log in more than once.
    async with app.state.session_factory() as session:
        await session.execute(
            update(EmailCode)
            .where(EmailCode.email == email, EmailCode.purpose == "admin_login")
            .values(created_at=utcnow() - timedelta(minutes=5))
        )
        await session.commit()

    requested = await client.post(
        "/api/v1/admin/auth/email-code",
        json={"email": email},
        headers={"Origin": ORIGIN},
    )
    assert requested.status_code == 200, requested.text

    async with app.state.session_factory() as session:
        code = await session.scalar(
            select(EmailCode.code_plain)
            .where(EmailCode.email == email, EmailCode.purpose == "admin_login")
            .order_by(EmailCode.id.desc())
            .limit(1)
        )
    assert code, "no admin login code was issued"

    response = await client.post(
        "/api/v1/admin/auth/login",
        json={"email": email, "code": code},
        headers={"Origin": ORIGIN},
    )
    assert response.status_code == 200, response.text
    return response.json()["csrf_token"]


def write_headers(csrf: str, origin: str = ORIGIN) -> dict[str, str]:
    return {"Origin": origin, "X-CSRF-Token": csrf}


async def upload_firmware(
    client: httpx.AsyncClient,
    csrf: str,
    *,
    version: str = "1.1.0",
    model: str = "desk-dock-s3",
    content: bytes | None = None,
    filename: str = "firmware.bin",
):
    content = content if content is not None else b"\xe9" + f"fw-{version}".encode() * 64
    return await client.post(
        "/api/v1/admin/firmwares",
        files={"file": (filename, content, "application/octet-stream")},
        data={"model": model, "version": version, "notes": "test"},
        headers=write_headers(csrf),
    )


def message_handler(app, dispatcher: FakeDispatcher) -> MessageHandler:
    return MessageHandler(app.state.settings, app.state.session_factory, dispatcher)


async def send_mqtt(handler: MessageHandler, device_id: str, suffix: str, payload: dict) -> None:
    topic = f"smartbottle/v1/devices/{device_id}/{suffix}"
    await handler.handle(topic, json.dumps(payload).encode())


async def device_online(
    handler: MessageHandler,
    device_id: str = "sim-dock-01",
    fw_version: str = "1.0.0",
    model: str = "desk-dock-s3",
) -> None:
    await send_mqtt(
        handler,
        device_id,
        "hello",
        {
            "v": 1,
            "device_id": device_id,
            "model": model,
            "fw_version": fw_version,
            "chip": "esp32s3",
            "mac": "aa:bb:cc:dd:ee:ff",
        },
    )
    await send_mqtt(
        handler,
        device_id,
        "status",
        {
            "v": 1,
            "device_id": device_id,
            "online": True,
            "model": model,
            "fw_version": fw_version,
            "ip": "192.168.1.5",
            "ssid": "home",
            "rssi_dbm": -50,
            "uptime_s": 100,
        },
    )
    await send_mqtt(
        handler,
        device_id,
        "heartbeat",
        {
            "v": 1,
            "device_id": device_id,
            "model": model,
            "fw_version": fw_version,
            "rssi_dbm": -48,
            "uptime_s": 110,
            "free_heap_bytes": 123456,
            "ip": "192.168.1.5",
            "ssid": "home",
            "weight_g": 400,
        },
    )


async def create_app_user(
    app,
    *,
    email: str = APP_USER_EMAIL,
    display_name: str = APP_USER_NAME,
    device_id: str | None = None,
) -> tuple[AppUser, str]:
    """Insert an app user (+ session, + optional device binding) directly."""
    token = generate_session_token()
    now = utcnow()
    bound_at = now - timedelta(days=7)
    async with app.state.session_factory() as session:
        user = AppUser(
            id=str(uuid4()),
            email=email,
            password_hash="",
            display_name=display_name,
            avatar="🐳",
        )
        session.add(user)
        await session.flush()
        session.add(
            AppSession(
                id=str(uuid4()),
                user_id=user.id,
                token_hash=hash_session_token(token),
                expires_at=now + timedelta(days=1),
            )
        )
        if device_id is not None:
            session.add(UserDevice(user_id=user.id, device_id=device_id, bound_at=bound_at))
        await session.commit()
    return user, token


def app_headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}
