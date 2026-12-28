from __future__ import annotations

import pytest
from sqlalchemy import select

from app.db.models import Device, UserDevice
from app.services import camera_source
from tests.conftest import (
    FakeDispatcher,
    app_headers,
    create_app_user,
    device_online,
    login,
    message_handler,
    send_mqtt,
    upload_firmware,
    write_headers,
)


async def _camera_online(handler, device_id: str, ip: str) -> None:
    await device_online(handler, device_id, model="camera-v1", fw_version="1.0.0")
    await send_mqtt(
        handler,
        device_id,
        "heartbeat",
        {
            "v": 1,
            "device_id": device_id,
            "model": "camera-v1",
            "fw_version": "1.0.0",
            "rssi_dbm": -45,
            "ip": ip,
            "ssid": "home",
        },
    )


async def _link(client, admin_headers, main_id: str, camera_id: str | None):
    return await client.patch(
        f"/api/v1/admin/devices/{main_id}",
        json={"camera_device_id": camera_id},
        headers=admin_headers,
    )


async def _linked_row(app, table, **where):
    async with app.state.session_factory() as session:
        query = select(table)
        for key, value in where.items():
            query = query.where(getattr(table, key) == value)
        return await session.scalar(query.limit(1))


@pytest.mark.asyncio
async def test_new_models_report_and_ota_target_by_hardware(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "cam-01", model="camera-v1", fw_version="1.0.0")
    await device_online(handler, "bottle-01", model="smart-bottle-s3", fw_version="1.0.9")
    await device_online(handler, "bottle-v2-01", model="bottle-v2", fw_version="1.0.0")

    async with app.state.session_factory() as session:
        camera = await session.get(Device, "cam-01")
        bottle = await session.get(Device, "bottle-01")
        bottle_v2 = await session.get(Device, "bottle-v2-01")
    assert camera.model == "unknown" and camera.hardware_model == "camera-v1"
    assert bottle.hardware_model == "smart-bottle-s3"
    assert bottle_v2.hardware_model == "bottle-v2"

    csrf = await login(client)
    admin_headers = write_headers(csrf)
    camera_fw = await upload_firmware(
        client, csrf, model="camera-v1", version="1.0.1"
    )
    assert camera_fw.status_code == 201, camera_fw.text
    v2_fw = await upload_firmware(client, csrf, model="bottle-v2", version="1.0.1")
    assert v2_fw.status_code == 201, v2_fw.text

    deployment = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": camera_fw.json()["id"], "target_type": "all"},
        headers=admin_headers,
    )
    assert deployment.status_code == 201, deployment.text
    assert deployment.json()["deployment"]["target"]["device_ids"] == ["cam-01"]

    v2_deployment = await client.post(
        "/api/v1/admin/deployments",
        json={"firmware_id": v2_fw.json()["id"], "target_type": "all"},
        headers=admin_headers,
    )
    assert v2_deployment.status_code == 201, v2_deployment.text
    assert v2_deployment.json()["deployment"]["target"]["device_ids"] == ["bottle-v2-01"]

    task = await client.post(
        "/api/v1/admin/provisioning/tasks",
        json={
            "device_id": "cam-prov-01",
            "model": "camera-v1",
            "wifi_ssid": "lab-wifi",
            "wifi_pass": "lab-pass",
        },
        headers=admin_headers,
    )
    assert task.status_code == 201, task.text
    provisioned = await _linked_row(app, Device, id="cam-prov-01")
    assert provisioned.hardware_model == "camera-v1"
    assert provisioned.claim_required is True


@pytest.mark.asyncio
async def test_admin_links_camera_and_app_bootstrap_exposes_it(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "bottle-01", model="smart-bottle-s3")
    await device_online(handler, "bottle-02", model="bottle-v2")
    await _camera_online(handler, "cam-01", "192.168.50.9")
    await _camera_online(handler, "cam-02", "192.168.50.10")
    csrf = await login(client)
    admin_headers = write_headers(csrf)

    linked = await _link(client, admin_headers, "bottle-01", "cam-01")
    assert linked.status_code == 200, linked.text
    assert linked.json()["camera_device_id"] == "cam-01"

    detail = await client.get("/api/v1/admin/devices/bottle-01")
    assert detail.status_code == 200
    assert detail.json()["camera"]["id"] == "cam-01"
    assert detail.json()["camera"]["linked_main_device_id"] == "bottle-01"

    camera_detail = await client.get("/api/v1/admin/devices/cam-01")
    assert camera_detail.json()["linked_main_device_id"] == "bottle-01"
    cameras = await client.get("/api/v1/admin/devices", params={"model": "camera-v1"})
    listed = {item["id"]: item for item in cameras.json()["items"]}
    assert listed["cam-01"]["linked_main_device_id"] == "bottle-01"
    assert listed["cam-02"]["linked_main_device_id"] is None

    # A camera can only be linked to one main device, and only camera-v1 targets
    # can be linked.
    occupied = await _link(client, admin_headers, "bottle-02", "cam-01")
    assert occupied.status_code == 409
    assert "已关联" in occupied.json()["detail"]
    not_camera = await _link(client, admin_headers, "bottle-02", "bottle-01")
    assert not_camera.status_code == 422
    assert "camera-v1" in not_camera.json()["detail"]
    self_link = await _link(client, admin_headers, "bottle-01", "bottle-01")
    assert self_link.status_code == 422
    camera_on_camera = await _link(client, admin_headers, "cam-02", "cam-01")
    assert camera_on_camera.status_code == 422
    missing = await _link(client, admin_headers, "bottle-01", "cam-missing")
    assert missing.status_code == 404

    # The app user is bound to the main device only and receives camera info.
    _user, token = await create_app_user(app, device_id="bottle-01")
    bootstrap = await client.get(
        "/api/v1/app/bootstrap",
        params={"device_id": "bottle-01"},
        headers=app_headers(token),
    )
    assert bootstrap.status_code == 200, bootstrap.text
    camera_view = bootstrap.json()["device"]["camera"]
    assert camera_view["id"] == "cam-01"
    assert camera_view["name"] == "cam-01"
    assert camera_view["model"] == "camera-v1"
    assert camera_view["online"] is True
    assert camera_view["fw_version"] == "1.0.0"
    assert camera_view["ip_address"] == "192.168.50.9"
    assert camera_view["last_seen_at"]
    options = await client.get("/api/v1/app/devices", headers=app_headers(token))
    assert [item["id"] for item in options.json()] == ["bottle-01"]

    unlinked = await _link(client, admin_headers, "bottle-01", None)
    assert unlinked.status_code == 200
    assert unlinked.json()["camera_device_id"] is None
    relinked = await _link(client, admin_headers, "bottle-02", "cam-01")
    assert relinked.status_code == 200, relinked.text


@pytest.mark.asyncio
async def test_camera_provisioning_identity_and_activation(client, app) -> None:
    csrf = await login(client)
    created = await client.post(
        "/api/v1/admin/provisioning/tasks",
        json={
            "device_id": "camera-0002",
            "model": "camera-v1",
            "wifi_ssid": "lab-wifi",
            "wifi_pass": "lab-pass",
        },
        headers=write_headers(csrf),
    )
    assert created.status_code == 201, created.text
    task_id = created.json()["task_id"]

    identity = await client.get(
        f"/api/v1/station/provisioning/tasks/{task_id}",
        headers={"X-Station-Key": "test-station-key"},
    )
    assert identity.status_code == 200, identity.text
    payload = identity.json()["identity"]
    assert payload["model"] == "camera-v1"
    assert payload["device_id"] == "camera-0002"
    assert payload["mqtt_username"] == "camera-0002"
    assert payload["activation_token"] == payload["mqtt_password"]

    activated = await client.post(
        "/api/v1/device/activate",
        json={
            "device_id": "camera-0002",
            "activation_token": payload["activation_token"],
            "fw_version": "1.0.0",
            "model": "camera-v1",
        },
    )
    assert activated.status_code == 200, activated.text
    camera = await _linked_row(app, Device, id="camera-0002")
    assert camera.hardware_model == "camera-v1"
    assert camera.model == "unknown"
    assert camera.status == "active"
    assert camera.fw_version == "1.0.0"


@pytest.mark.asyncio
async def test_camera_device_cannot_bind_or_claim(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await _camera_online(handler, "cam-01", "192.168.50.9")
    camera = await _linked_row(app, Device, id="cam-01")
    bind_code = camera.bind_code
    _user, token = await create_app_user(app)
    headers = app_headers(token)
    app.state.settings.app_auto_bind_after_provision = True

    direct = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "cam-01", "bind_code": bind_code},
        headers=headers,
    )
    assert direct.status_code == 409
    assert "摄像头设备" in direct.json()["detail"]
    auto = await client.post("/api/v1/app/devices/cam-01/claim-auto", headers=headers)
    assert auto.status_code == 409
    claim = await client.post(
        "/api/v1/app/devices/cam-01/claim-code", headers=headers
    )
    assert claim.status_code == 409
    binding = await _linked_row(app, UserDevice, device_id="cam-01")
    assert binding is None


@pytest.mark.asyncio
async def test_live_frame_uses_linked_camera_and_reports_source(
    client, app, monkeypatch
) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "bottle-01", model="smart-bottle-s3")
    await _camera_online(handler, "cam-01", "192.168.50.9")
    csrf = await login(client)
    admin_headers = write_headers(csrf)
    linked = await _link(client, admin_headers, "bottle-01", "cam-01")
    assert linked.status_code == 200
    _user, token = await create_app_user(app, device_id="bottle-01")
    headers = app_headers(token)
    requested: list[str] = []

    def fake_board_frame(ip: str):
        requested.append(ip)
        return b"\xff\xd8camera-jpeg\xff\xd9", ""

    monkeypatch.setattr(camera_source, "board_frame", fake_board_frame)
    live = await client.get(
        "/api/v1/app/posture/live",
        params={"device_id": "bottle-01"},
        headers=headers,
    )
    assert live.status_code == 200, live.text
    assert live.content == b"\xff\xd8camera-jpeg\xff\xd9"
    assert live.headers["x-camera-source"] == "camera"
    assert requested[-1] == "192.168.50.9"

    unlinked = await _link(client, admin_headers, "bottle-01", None)
    assert unlinked.status_code == 200
    legacy = await client.get(
        "/api/v1/app/posture/live",
        params={"device_id": "bottle-01"},
        headers=headers,
    )
    assert legacy.status_code == 200, legacy.text
    assert legacy.headers["x-camera-source"] == "board"
    assert requested[-1] == "192.168.1.5"


@pytest.mark.asyncio
async def test_live_frame_rejects_missing_camera_or_camera_ip(
    client, app, monkeypatch
) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "bottle-01", model="bottle-v2")
    await send_mqtt(
        handler,
        "cam-nip",
        "hello",
        {"v": 1, "device_id": "cam-nip", "model": "camera-v1", "fw_version": "1.0.0"},
    )
    csrf = await login(client)
    admin_headers = write_headers(csrf)
    linked = await _link(client, admin_headers, "bottle-01", "cam-nip")
    assert linked.status_code == 200, linked.text
    _user, token = await create_app_user(app, device_id="bottle-01")

    no_ip = await client.get(
        "/api/v1/app/posture/live",
        params={"device_id": "bottle-01"},
        headers=app_headers(token),
    )
    assert no_ip.status_code == 409
    assert "还没上报局域网 IP" in no_ip.json()["detail"]

    async with app.state.session_factory() as session:
        camera = await session.get(Device, "cam-nip")
        camera.ip_address = "192.168.50.11"
        await session.commit()
    monkeypatch.setattr(
        camera_source, "board_frame", lambda _ip: (None, "device_unreachable")
    )
    unreachable = await client.get(
        "/api/v1/app/posture/live",
        params={"device_id": "bottle-01"},
        headers=app_headers(token),
    )
    assert unreachable.status_code == 503
    assert unreachable.json()["detail"] == "device_unreachable"

    async with app.state.session_factory() as session:
        camera = await session.get(Device, "cam-nip")
        await session.delete(camera)
        await session.commit()
    missing = await client.get(
        "/api/v1/app/posture/live",
        params={"device_id": "bottle-01"},
        headers=app_headers(token),
    )
    assert missing.status_code == 409
    assert "不存在" in missing.json()["detail"]
