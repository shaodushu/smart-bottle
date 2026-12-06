from __future__ import annotations

import json
from pathlib import Path

import httpx
import pytest
import pytest_asyncio

from app.core.config import Settings
from app.main import create_app
from app.mqtt.handlers import MessageHandler

ADMIN_USER = "admin"
ADMIN_PASSWORD = "admin-password-123"
ORIGIN = "http://localhost:3000"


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


@pytest.fixture
def settings(tmp_path: Path) -> Settings:
    return Settings(
        admin_password=ADMIN_PASSWORD,
        secret_key="test-secret-key",
        mqtt_enabled=False,
        enable_docs=False,
        app_api_token="test-app-token",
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


async def login(client: httpx.AsyncClient) -> str:
    response = await client.post(
        "/api/v1/admin/auth/login",
        json={"username": ADMIN_USER, "password": ADMIN_PASSWORD},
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
