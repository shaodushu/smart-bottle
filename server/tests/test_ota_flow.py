from __future__ import annotations

import hashlib
from datetime import timedelta

import httpx
import pytest

from app.core.time import utcnow
from app.db.models import Device
from app.mqtt.dispatcher import OtaDispatcher
from app.services.device_service import mark_stale_devices_offline
from tests.conftest import (
    FakeDispatcher,
    FakeMqtt,
    device_online,
    login,
    message_handler,
    send_mqtt,
    upload_firmware,
    write_headers,
)


@pytest.mark.asyncio
async def test_upload_list_and_download(client: httpx.AsyncClient) -> None:
    csrf = await login(client)
    content = b"\xe9" + b"hello-firmware" * 100
    response = await upload_firmware(client, csrf, version="1.1.0", content=content)
    assert response.status_code == 201, response.text
    release = response.json()
    assert release["sha256"] == hashlib.sha256(content).hexdigest()
    assert release["size_bytes"] == len(content)

    listing = await client.get("/api/v1/admin/firmwares")
    assert listing.status_code == 200
    assert listing.json()["total"] == 1
    assert listing.json()["items"][0]["version"] == "1.1.0"

    download = await client.get(f"/api/v1/admin/firmwares/{release['id']}/download")
    assert download.status_code == 200
    assert download.content == content
    assert download.headers["x-firmware-sha256"] == release["sha256"]


@pytest.mark.asyncio
async def test_upload_validation(client: httpx.AsyncClient) -> None:
    csrf = await login(client)
    bad_ext = await client.post(
        "/api/v1/admin/firmwares",
        files={"file": ("fw.txt", b"\xe9test")},
        data={"model": "desk-dock-s3", "version": "1.0.0"},
        headers=write_headers(csrf),
    )
    assert bad_ext.status_code == 422

    bad_magic = await upload_firmware(client, csrf, content=b"not-an-image")
    assert bad_magic.status_code == 422

    empty = await upload_firmware(client, csrf, version="1.0.1", content=b"")
    assert empty.status_code == 422

    duplicate_version = await upload_firmware(client, csrf, version="1.2.0")
    assert duplicate_version.status_code == 201
    second = await upload_firmware(client, csrf, version="1.2.0", content=b"\xe9different-content")
    assert second.status_code == 409


@pytest.mark.asyncio
async def test_ota_flow_success(client, app) -> None:
    csrf = await login(client)
    content = b"\xe9" + b"ota-image" * 200
    upload = await upload_firmware(client, csrf, version="1.1.0", content=content)
    assert upload.status_code == 201, upload.text
    firmware = upload.json()

    dispatcher = FakeDispatcher()
    handler = message_handler(app, dispatcher)
    await device_online(handler, fw_version="1.0.0")

    device = await client.get("/api/v1/admin/devices/sim-dock-01")
    assert device.status_code == 200
    assert device.json()["online"] is True
    assert device.json()["fw_version"] == "1.0.0"

    created = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": firmware["id"], "target_type": "all"},
        headers=write_headers(csrf),
    )
    assert created.status_code == 201, created.text
    deployment_id = created.json()["deployment"]["id"]

    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    task = detail.json()["tasks"][0]
    assert task["status"] == "pending"

    mqtt = FakeMqtt()
    ota = OtaDispatcher(app.state.settings, app.state.session_factory, mqtt)
    await ota.dispatch_once()
    assert len(mqtt.published) == 1
    topic, payload, retain = mqtt.published[0]
    assert topic == "smartbottle/v1/devices/sim-dock-01/ota/command"
    assert retain is False
    assert payload["firmware"]["sha256"] == hashlib.sha256(content).hexdigest()

    from urllib.parse import urlparse

    parsed = urlparse(payload["firmware"]["url"])
    device_client_transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(
        transport=device_client_transport, base_url="http://test"
    ) as anonymous:
        download = await anonymous.get(f"{parsed.path}?{parsed.query}")
        assert download.status_code == 200
        assert download.content == content

    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    assert detail.json()["status"] == "running"
    assert detail.json()["in_progress_count"] == 1
    task_id = detail.json()["tasks"][0]["id"]

    await send_mqtt(
        handler,
        "sim-dock-01",
        "ota/progress",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "task_id": task_id,
            "attempt": 1,
            "state": "downloading",
            "progress": 40,
        },
    )
    await send_mqtt(
        handler,
        "sim-dock-01",
        "ota/result",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "task_id": task_id,
            "attempt": 1,
            "state": "success",
            "from_version": "1.0.0",
            "to_version": "1.1.0",
        },
    )

    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    assert detail.json()["status"] == "success"
    assert detail.json()["success_count"] == 1

    device = await client.get("/api/v1/admin/devices/sim-dock-01")
    assert device.json()["fw_version"] == "1.1.0"

    # A late duplicate result must not regress or duplicate anything.
    await send_mqtt(
        handler,
        "sim-dock-01",
        "ota/result",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "task_id": task_id,
            "attempt": 1,
            "state": "failed",
            "error_code": "late",
        },
    )
    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    assert detail.json()["status"] == "success"


@pytest.mark.asyncio
async def test_lwt_offline_and_stale_sweeper(client, app) -> None:
    csrf = await login(client)
    _ = csrf
    dispatcher = FakeDispatcher()
    handler = message_handler(app, dispatcher)
    await device_online(handler)

    device = await client.get("/api/v1/admin/devices/sim-dock-01")
    assert device.json()["online"] is True

    # Move the heartbeat older than the 5s LWT grace window.
    async with app.state.session_factory() as session:
        row = await session.get(Device, "sim-dock-01")
        row.last_heartbeat_at = utcnow() - timedelta(seconds=10)
        row.last_status_at = utcnow() - timedelta(seconds=10)
        await session.commit()

    await send_mqtt(
        handler,
        "sim-dock-01",
        "status",
        {"v": 1, "device_id": "sim-dock-01", "online": False, "reason": "lwt"},
    )
    device = await client.get("/api/v1/admin/devices/sim-dock-01")
    assert device.json()["online"] is False
    assert device.json()["offline_reason"] == "lwt"

    await send_mqtt(
        handler,
        "sim-dock-01",
        "status",
        {"v": 1, "device_id": "sim-dock-01", "online": True, "fw_version": "1.0.0"},
    )
    assert (await client.get("/api/v1/admin/devices/sim-dock-01")).json()["online"] is True

    async with app.state.session_factory() as session:
        row = await session.get(Device, "sim-dock-01")
        row.last_seen_at = utcnow() - timedelta(seconds=120)
        await session.commit()
        changed = await mark_stale_devices_offline(session, app.state.settings)
        await session.commit()
        assert changed == 1
    device = await client.get("/api/v1/admin/devices/sim-dock-01")
    assert device.json()["online"] is False
    assert device.json()["offline_reason"] == "stale"
