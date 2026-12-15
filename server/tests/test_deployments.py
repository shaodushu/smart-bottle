from __future__ import annotations

import pytest
from sqlalchemy import select

from app.db.models import Device, UpgradeTask
from app.mqtt.dispatcher import OtaDispatcher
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


async def _create_device(
    app,
    device_id: str,
    *,
    model: str = "desk-dock-s3",
    fw_version: str = "1.0.0",
) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, device_id=device_id, model=model, fw_version=fw_version)


@pytest.mark.asyncio
async def test_deployment_targeting_model_and_online_filters(client, app) -> None:
    csrf = await login(client)
    await _create_device(app, "dock-01", model="desk-dock-s3", fw_version="1.0.0")
    await _create_device(app, "base-01", model="bottle-base-c3", fw_version="0.9.0")

    upload = await upload_firmware(client, csrf, model="desk-dock-s3", version="1.1.0")
    assert upload.status_code == 201, upload.text
    firmware_id = upload.json()["id"]

    created = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": firmware_id, "target_type": "all"},
        headers=write_headers(csrf),
    )
    assert created.status_code == 201
    deployment = created.json()["deployment"]
    assert deployment["total_count"] == 1
    assert deployment["target"]["device_ids"] == ["dock-01"]

    duplicate = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": firmware_id, "target_type": "devices", "device_ids": ["base-01"]},
        headers=write_headers(csrf),
    )
    assert duplicate.status_code == 422

    offline_only = await client.post(
        "/api/v1/admin/deployments",
        json={
            "firmware_id": firmware_id,
            "target_type": "all",
            "online_only": True,
        },
        headers=write_headers(csrf),
    )
    # Both devices are online, so this still targets the dock.
    assert offline_only.status_code == 201

    async with app.state.session_factory() as session:
        device = await session.get(Device, "dock-01")
        device.online = False
        await session.commit()

    all_offline = await client.post(
        "/api/v1/admin/deployments",
        json={
            "firmware_id": firmware_id,
            "target_type": "all",
            "online_only": True,
        },
        headers=write_headers(csrf),
    )
    assert all_offline.status_code == 409


@pytest.mark.asyncio
async def test_offline_device_receives_pending_task_on_reconnect(client, app) -> None:
    csrf = await login(client)
    await _create_device(app, "dock-02", fw_version="1.0.0")
    upload = await upload_firmware(client, csrf, version="1.1.0")
    firmware_id = upload.json()["id"]

    async with app.state.session_factory() as session:
        device = await session.get(Device, "dock-02")
        device.online = False
        await session.commit()

    created = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": firmware_id, "target_type": "all"},
        headers=write_headers(csrf),
    )
    assert created.status_code == 201
    deployment_id = created.json()["deployment"]["id"]

    mqtt = FakeMqtt()
    ota = OtaDispatcher(app.state.settings, app.state.session_factory, mqtt)
    await ota.dispatch_once()
    assert mqtt.published == []

    handler = message_handler(app, FakeDispatcher())
    await send_mqtt(
        handler,
        "dock-02",
        "status",
        {
            "v": 1,
            "device_id": "dock-02",
            "online": True,
            "model": "desk-dock-s3",
            "fw_version": "1.0.0",
        },
    )
    await ota.dispatch_once()
    assert len(mqtt.published) == 1

    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    task_id = detail.json()["tasks"][0]["id"]
    await send_mqtt(
        handler,
        "dock-02",
        "ota/result",
        {
            "v": 1,
            "device_id": "dock-02",
            "task_id": task_id,
            "attempt": 1,
            "state": "success",
            "from_version": "1.0.0",
            "to_version": "1.1.0",
        },
    )
    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    assert detail.json()["status"] == "success"


@pytest.mark.asyncio
async def test_failed_task_retry_and_cancel(client, app) -> None:
    csrf = await login(client)
    await _create_device(app, "dock-03", fw_version="1.0.0")
    upload = await upload_firmware(client, csrf, version="1.1.0")
    firmware_id = upload.json()["id"]

    created = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": firmware_id, "target_type": "all"},
        headers=write_headers(csrf),
    )
    deployment_id = created.json()["deployment"]["id"]

    mqtt = FakeMqtt()
    ota = OtaDispatcher(app.state.settings, app.state.session_factory, mqtt)
    await ota.dispatch_once()
    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    task_id = detail.json()["tasks"][0]["id"]

    handler = message_handler(app, FakeDispatcher())
    await send_mqtt(
        handler,
        "dock-03",
        "ota/result",
        {
            "v": 1,
            "device_id": "dock-03",
            "task_id": task_id,
            "attempt": 1,
            "state": "failed",
            "error_code": "sha256_mismatch",
            "error_message": "校验失败",
        },
    )
    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    assert detail.json()["status"] == "failed"

    retried = await client.post(
        f"/api/v1/admin/deployments/{deployment_id}/retry",
        json={},
        headers=write_headers(csrf),
    )
    assert retried.status_code == 202
    assert retried.json()["retried"] == 1

    async with app.state.session_factory() as session:
        task = (
            await session.execute(select(UpgradeTask).where(UpgradeTask.id == task_id))
        ).scalar_one()
        assert task.attempt == 2
        assert task.status == "pending"

    mqtt.published.clear()
    await ota.dispatch_once()
    assert len(mqtt.published) == 1

    cancelled = await client.post(
        f"/api/v1/admin/deployments/{deployment_id}/cancel",
        headers=write_headers(csrf),
    )
    assert cancelled.status_code == 202
    assert cancelled.json()["cancelled"] == 1
    detail = await client.get(f"/api/v1/admin/deployments/{deployment_id}")
    assert detail.json()["status"] == "cancelled"

@pytest.mark.asyncio
async def test_smart_bottle_firmware_upload_and_targeting(client, app) -> None:
    csrf = await login(client)
    await _create_device(app, "bottle-01", model="smart-bottle-s3", fw_version="1.0.1")
    await _create_device(app, "dock-01", model="desk-dock-s3", fw_version="1.0.0")

    async with app.state.session_factory() as session:
        bottle = await session.get(Device, "bottle-01")
        assert bottle is not None
        assert bottle.model == "unknown"
        assert bottle.hardware_model == "smart-bottle-s3"

    upload = await upload_firmware(client, csrf, model="smart-bottle-s3", version="1.0.2")
    assert upload.status_code == 201, upload.text
    firmware_id = upload.json()["id"]

    created = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": firmware_id, "target_type": "all"},
        headers=write_headers(csrf),
    )
    assert created.status_code == 201, created.text
    deployment = created.json()["deployment"]
    assert deployment["total_count"] == 1
    assert deployment["target"]["device_ids"] == ["bottle-01"]

    mismatched = await client.post(
        "/api/v1/admin/deployments",
        json={
            "firmware_id": firmware_id,
            "target_type": "devices",
            "device_ids": ["dock-01"],
        },
        headers=write_headers(csrf),
    )
    assert mismatched.status_code == 422
