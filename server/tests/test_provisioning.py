from __future__ import annotations

import hashlib
import secrets
from datetime import timedelta

import pytest
from sqlalchemy import select

from app.core.constants import DeviceStatus, ProvisioningTaskStatus
from app.core.time import utcnow
from app.db.models import Device, DeviceEvent, ProvisioningTask
from tests.conftest import (
    FakeDispatcher,
    app_headers,
    create_app_user,
    login,
    message_handler,
    send_mqtt,
    write_headers,
)

STATION_HEADERS = {"X-Station-Key": "test-station-key"}
CLAIM_CODE = "654321"


@pytest.fixture
async def admin_headers(client) -> dict[str, str]:
    return write_headers(await login(client))


@pytest.fixture
def claim_inbox(monkeypatch) -> list[dict]:
    sent: list[dict] = []

    async def fake_send(settings, to_email, code, purpose, ttl_seconds=None):
        sent.append(
            {
                "email": to_email,
                "code": code,
                "purpose": purpose,
                "ttl_seconds": ttl_seconds,
            }
        )
        return True

    monkeypatch.setattr("app.services.provisioning_service.send_code_email", fake_send)
    monkeypatch.setattr(
        "app.services.provisioning_service.generate_email_code", lambda: CLAIM_CODE
    )
    return sent


async def create_task_via_api(
    client,
    admin_headers: dict[str, str],
    *,
    device_id: str = "cam-0001",
    model: str = "smart-bottle-s3",
    wifi_ssid: str | None = "lab-wifi",
    wifi_pass: str | None = "lab-pass",
) -> dict:
    response = await client.post(
        "/api/v1/admin/provisioning/tasks",
        json={
            "device_id": device_id,
            "model": model,
            "wifi_ssid": wifi_ssid,
            "wifi_pass": wifi_pass,
        },
        headers=admin_headers,
    )
    assert response.status_code == 201, response.text
    return response.json()


async def task_identity(client, task_id: str) -> dict:
    response = await client.get(
        f"/api/v1/station/provisioning/tasks/{task_id}", headers=STATION_HEADERS
    )
    assert response.status_code == 200, response.text
    return response.json()["identity"]


async def activate(client, device_id: str, token: str) -> None:
    response = await client.post(
        "/api/v1/device/activate",
        json={
            "device_id": device_id,
            "activation_token": token,
            "fw_version": "1.2.0",
            "model": "smart-bottle-s3",
        },
    )
    assert response.status_code == 200, response.text


async def test_admin_creates_task_and_station_fetches_identity(
    client, app, admin_headers
) -> None:
    created = await create_task_via_api(client, admin_headers)

    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0001")
        task = await session.get(ProvisioningTask, created["task_id"])
    assert device is not None
    assert device.status == DeviceStatus.PENDING.value
    assert device.claim_required is True
    assert device.hardware_model == "smart-bottle-s3"
    assert device.activation_token_hash
    assert task is not None and task.mqtt_password

    unauth = await client.get(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}"
    )
    assert unauth.status_code == 401
    wrong = await client.get(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}",
        headers={"X-Station-Key": "wrong"},
    )
    assert wrong.status_code == 401

    identity = await task_identity(client, created["task_id"])
    assert identity["device_id"] == "cam-0001"
    assert identity["model"] == "smart-bottle-s3"
    assert identity["mqtt_username"] == "cam-0001"
    assert len(identity["mqtt_password"]) == 32
    assert identity["activation_token"] == identity["mqtt_password"]
    assert identity["mqtt_uri"] == "ws://127.0.0.1:8080/mqtt"
    assert identity["api_base"] == "http://test"
    assert identity["wifi_ssid"] == "lab-wifi"

    async with app.state.session_factory() as session:
        task = await session.get(ProvisioningTask, created["task_id"])
    assert task.status == ProvisioningTaskStatus.FETCHED.value
    assert task.fetched_at is not None

    # Fetching again before completion is idempotent.
    again = await client.get(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}",
        headers=STATION_HEADERS,
    )
    assert again.status_code == 200

    done = await client.post(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}/result",
        json={
            "result": "success",
            "station_id": "station-01",
            "fw_version": "1.2.0",
            "firmware_sha256": "a" * 64,
        },
        headers=STATION_HEADERS,
    )
    assert done.status_code == 200, done.text
    assert done.json()["status"] == ProvisioningTaskStatus.SUCCESS.value

    async with app.state.session_factory() as session:
        task = await session.get(ProvisioningTask, created["task_id"])
        device = await session.get(Device, "cam-0001")
    assert task.mqtt_password == ""
    assert device.provisioned_at is not None

    # Completed tasks are no longer downloadable.
    closed = await client.get(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}",
        headers=STATION_HEADERS,
    )
    assert closed.status_code == 409


async def test_admin_lists_provisioning_tasks(client, app, admin_headers) -> None:
    first = await create_task_via_api(client, admin_headers, device_id="cam-list-01")
    second = await create_task_via_api(
        client,
        admin_headers,
        device_id="cam-list-02",
        model="desk-dock-s3",
        wifi_ssid=None,
        wifi_pass=None,
    )

    listing = await client.get(
        "/api/v1/admin/provisioning/tasks", headers=admin_headers
    )
    assert listing.status_code == 200, listing.text
    body = listing.json()
    assert body["total"] == 2
    assert {item["device_id"] for item in body["items"]} == {
        "cam-list-01",
        "cam-list-02",
    }
    item = next(
        entry for entry in body["items"] if entry["device_id"] == "cam-list-01"
    )
    assert item["task_id"] == first["task_id"]
    assert item["device_name"] == "cam-list-01"
    assert item["device_status"] == DeviceStatus.PENDING.value
    assert item["status"] == ProvisioningTaskStatus.PENDING.value
    assert item["created_by"] == "admin"
    # The task list never exposes MQTT or activation secrets.
    assert "mqtt_password" not in item
    assert "activation_token" not in item

    detail = await client.get(
        f"/api/v1/admin/provisioning/tasks/{second['task_id']}",
        headers=admin_headers,
    )
    assert detail.status_code == 200, detail.text
    assert detail.json()["model"] == "desk-dock-s3"

    await task_identity(client, first["task_id"])
    filtered = await client.get(
        f"/api/v1/admin/provisioning/tasks?status={ProvisioningTaskStatus.FETCHED.value}",
        headers=admin_headers,
    )
    assert filtered.status_code == 200, filtered.text
    assert filtered.json()["total"] == 1
    assert filtered.json()["items"][0]["task_id"] == first["task_id"]

    search = await client.get(
        "/api/v1/admin/provisioning/tasks?q=list-02", headers=admin_headers
    )
    assert search.status_code == 200, search.text
    assert search.json()["total"] == 1
    assert search.json()["items"][0]["task_id"] == second["task_id"]

    paged = await client.get(
        "/api/v1/admin/provisioning/tasks?page=1&page_size=1", headers=admin_headers
    )
    assert paged.status_code == 200, paged.text
    assert paged.json()["total"] == 2
    assert len(paged.json()["items"]) == 1


async def test_task_validation_and_failure_retry(client, app, admin_headers) -> None:
    bad_model = await client.post(
        "/api/v1/admin/provisioning/tasks",
        json={"device_id": "cam-0002", "model": "no-such-board"},
        headers=admin_headers,
    )
    assert bad_model.status_code == 422

    created = await create_task_via_api(
        client, admin_headers, device_id="cam-0002"
    )
    missing = await client.get(
        "/api/v1/station/provisioning/tasks/nope", headers=STATION_HEADERS
    )
    assert missing.status_code == 404

    await task_identity(client, created["task_id"])
    failed = await client.post(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}/result",
        json={"result": "failed", "error": "flash timeout"},
        headers=STATION_HEADERS,
    )
    assert failed.status_code == 200
    assert failed.json()["status"] == ProvisioningTaskStatus.FAILED.value

    # A failed task can be fetched again, and the password is retained.
    identity = await task_identity(client, created["task_id"])
    assert len(identity["mqtt_password"]) == 32

    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0002")
    assert device.status == DeviceStatus.PENDING.value


async def test_device_activation(client, app, admin_headers) -> None:
    created = await create_task_via_api(
        client, admin_headers, device_id="cam-0003"
    )
    identity = await task_identity(client, created["task_id"])

    wrong = await client.post(
        "/api/v1/device/activate",
        json={"device_id": "cam-0003", "activation_token": "f" * 32},
    )
    assert wrong.status_code == 401

    await activate(client, "cam-0003", identity["activation_token"])

    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0003")
        events = (
            await session.scalars(
                select(DeviceEvent).where(DeviceEvent.device_id == "cam-0003")
            )
        ).all()
    assert device.status == DeviceStatus.ACTIVE.value
    assert device.activated_at is not None
    assert device.fw_version == "1.2.0"
    assert any(event.type == "activated" for event in events)

    # Activation is idempotent (device may reboot and call again).
    await activate(client, "cam-0003", identity["activation_token"])
    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0003")
    assert device.status == DeviceStatus.ACTIVE.value


async def test_claim_code_email_flow(
    client, app, admin_headers, claim_inbox
) -> None:
    created = await create_task_via_api(
        client, admin_headers, device_id="cam-0004"
    )
    identity = await task_identity(client, created["task_id"])
    user, token = await create_app_user(app)
    headers = app_headers(token)

    # Not activated yet: claiming is rejected.
    early = await client.post(
        "/api/v1/app/devices/cam-0004/claim-code", headers=headers
    )
    assert early.status_code == 404

    await activate(client, "cam-0004", identity["activation_token"])

    sent = await client.post(
        "/api/v1/app/devices/cam-0004/claim-code", headers=headers
    )
    assert sent.status_code == 202, sent.text
    assert sent.json()["message"] == "认领码已发送到账号邮箱"
    assert claim_inbox[-1] == {
        "email": user.email,
        "code": CLAIM_CODE,
        "purpose": "claim",
        "ttl_seconds": 600,
    }

    # Cooldown blocks an immediate resend.
    too_soon = await client.post(
        "/api/v1/app/devices/cam-0004/claim-code", headers=headers
    )
    assert too_soon.status_code == 429

    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0004")
    assert device.claim_code_hash
    assert device.claim_code_expires_at is not None

    wrong = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "cam-0004", "bind_code": "111111"},
        headers=headers,
    )
    assert wrong.status_code == 404
    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0004")
    assert device.claim_code_attempts == 1

    bound = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "cam-0004", "bind_code": CLAIM_CODE},
        headers=headers,
    )
    assert bound.status_code == 200, bound.text
    assert bound.json()["id"] == "cam-0004"
    assert bound.json()["paired"] is True

    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0004")
    assert device.status == DeviceStatus.BOUND.value
    assert device.claim_code_hash is None
    assert device.bind_code is None

    # The one-time code cannot be reused.
    _, other_token = await create_app_user(
        app, email="second@test.dev", display_name="第二位"
    )
    reused = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "cam-0004", "bind_code": CLAIM_CODE},
        headers=app_headers(other_token),
    )
    assert reused.status_code == 409

    unbound = await client.delete("/api/v1/app/devices/cam-0004", headers=headers)
    assert unbound.status_code == 204
    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0004")
    assert device.status == DeviceStatus.ACTIVE.value


async def test_claim_code_expiry_and_attempt_limit(
    client, app, admin_headers, claim_inbox
) -> None:
    created = await create_task_via_api(
        client, admin_headers, device_id="cam-0005"
    )
    identity = await task_identity(client, created["task_id"])
    await activate(client, "cam-0005", identity["activation_token"])
    _, token = await create_app_user(app, email="expiry@test.dev")
    headers = app_headers(token)

    await client.post("/api/v1/app/devices/cam-0005/claim-code", headers=headers)
    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0005")
        device.claim_code_expires_at = utcnow() - timedelta(seconds=1)
        await session.commit()

    expired = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "cam-0005", "bind_code": CLAIM_CODE},
        headers=headers,
    )
    assert expired.status_code == 404

    # Request a fresh code and exhaust the attempt budget.
    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0005")
        device.claim_code_sent_at = utcnow() - timedelta(minutes=2)
        await session.commit()
    await client.post("/api/v1/app/devices/cam-0005/claim-code", headers=headers)

    for _ in range(5):
        attempt = await client.post(
            "/api/v1/app/devices/bind",
            json={"device_id": "cam-0005", "bind_code": "000000"},
            headers=headers,
        )
        assert attempt.status_code == 404

    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0005")
    assert device.claim_code_hash is None

    # Even the correct code no longer works after lockout.
    locked = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "cam-0005", "bind_code": CLAIM_CODE},
        headers=headers,
    )
    assert locked.status_code == 404


async def test_claim_code_hourly_limit(
    client, app, admin_headers, claim_inbox, settings
) -> None:
    created = await create_task_via_api(
        client, admin_headers, device_id="cam-0006"
    )
    identity = await task_identity(client, created["task_id"])
    await activate(client, "cam-0006", identity["activation_token"])
    _, token = await create_app_user(app, email="limit@test.dev")
    headers = app_headers(token)

    for _ in range(settings.claim_code_hourly_limit):
        await client.post(
            "/api/v1/app/devices/cam-0006/claim-code", headers=headers
        )
        async with app.state.session_factory() as session:
            device = await session.get(Device, "cam-0006")
            device.claim_code_sent_at = utcnow() - timedelta(minutes=2)
            await session.commit()

    blocked = await client.post(
        "/api/v1/app/devices/cam-0006/claim-code", headers=headers
    )
    assert blocked.status_code == 429
    assert "次数" in blocked.json()["detail"]


async def test_legacy_device_rejects_email_claim(
    client, app, claim_inbox
) -> None:
    async with app.state.session_factory() as session:
        session.add(
            Device(
                id="legacy-01",
                name="legacy-01",
                model="desk-dock-s3",
                status=DeviceStatus.ACTIVE.value,
                claim_required=False,
                bind_code="ABCD-EFGH-JKLM",
            )
        )
        await session.commit()
    _, token = await create_app_user(app, email="legacy@test.dev")
    response = await client.post(
        "/api/v1/app/devices/legacy-01/claim-code",
        headers=app_headers(token),
    )
    assert response.status_code == 409
    assert "绑定码" in response.json()["detail"]
    assert claim_inbox == []


async def test_mqtt_allowlist_drops_unknown_devices(client, app, settings) -> None:
    settings.device_auto_register = False
    handler = message_handler(app, FakeDispatcher())

    await send_mqtt(
        handler,
        "ghost-01",
        "hello",
        {
            "v": 1,
            "device_id": "ghost-01",
            "model": "desk-dock-s3",
            "fw_version": "1.0.0",
        },
    )
    async with app.state.session_factory() as session:
        ghost = await session.get(Device, "ghost-01")
    assert ghost is None

    # Pre-created devices are allowed through and activate on first report.
    async with app.state.session_factory() as session:
        session.add(
            Device(
                id="cam-0007",
                name="cam-0007",
                model="unknown",
                status=DeviceStatus.PENDING.value,
                claim_required=True,
            )
        )
        await session.commit()

    await send_mqtt(
        handler,
        "cam-0007",
        "hello",
        {
            "v": 1,
            "device_id": "cam-0007",
            "model": "smart-bottle-s3",
            "fw_version": "1.2.0",
        },
    )
    async with app.state.session_factory() as session:
        device = await session.get(Device, "cam-0007")
    assert device is not None
    assert device.status == DeviceStatus.ACTIVE.value
    assert device.model == "unknown"


async def test_revoke_disables_device(client, app, admin_headers) -> None:
    from app.services.provisioning_service import revoke_device

    created = await create_task_via_api(
        client, admin_headers, device_id="cam-0008"
    )
    _ = created
    async with app.state.session_factory() as session:
        device = await revoke_device(
            session, app.state.settings, device_id="cam-0008"
        )
    assert device.status == DeviceStatus.DISABLED.value

    identity = await task_identity(client, created["task_id"])
    denied = await client.post(
        "/api/v1/device/activate",
        json={
            "device_id": "cam-0008",
            "activation_token": identity["activation_token"],
        },
    )
    assert denied.status_code == 403


async def test_admin_resend_claim_code_and_revoke(
    client, app, admin_headers, claim_inbox
) -> None:
    from app.services.provisioning_service import activate_device

    created = await create_task_via_api(
        client, admin_headers, device_id="cam-0009"
    )
    identity = await task_identity(client, created["task_id"])
    async with app.state.session_factory() as session:
        await activate_device(
            session,
            app.state.settings,
            device_id="cam-0009",
            activation_token=identity["activation_token"],
        )

    sent = await client.post(
        "/api/v1/admin/devices/cam-0009/claim-code/resend",
        json={"email": "support@test.dev"},
        headers=admin_headers,
    )
    assert sent.status_code == 200, sent.text
    assert claim_inbox[-1]["email"] == "support@test.dev"
    assert claim_inbox[-1]["purpose"] == "claim"

    too_soon = await client.post(
        "/api/v1/admin/devices/cam-0009/claim-code/resend",
        json={"email": "support@test.dev"},
        headers=admin_headers,
    )
    assert too_soon.status_code == 429

    revoked = await client.post(
        "/api/v1/admin/devices/cam-0009/revoke", headers=admin_headers
    )
    assert revoked.status_code == 200, revoked.text
    assert revoked.json()["status"] == DeviceStatus.DISABLED.value

    listing = await client.get(
        "/api/v1/admin/devices",
        params={"status": DeviceStatus.DISABLED.value},
        headers=admin_headers,
    )
    assert listing.status_code == 200
    ids = [item["id"] for item in listing.json()["items"]]
    assert "cam-0009" in ids
    assert listing.json()["items"][0]["status"] == DeviceStatus.DISABLED.value


async def test_device_onboarding_describes_real_provisioning_flow(
    client, admin_headers
) -> None:
    response = await client.get(
        "/api/v1/admin/device-onboarding", headers=admin_headers
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["provisioning_model"] == "smart-bottle-s3"
    assert body["api_base"] == "http://test"
    assert body["activation_api"].endswith("/api/v1/device/activate")
    assert "mqtt_auth" in body
    assert "mqtt_username" not in body
    assert "simulator_command" not in body


async def test_station_pairing_approval_and_revoke(client, admin_headers) -> None:
    token = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(token.encode("utf-8")).hexdigest()
    started = await client.post(
        "/api/v1/station/pair/start",
        json={"station_name": "lab-mac", "token_hash": token_hash},
    )
    assert started.status_code == 201, started.text
    started_body = started.json()
    station_id = started_body["pairing_id"]
    device_code = started_body["device_code"]
    user_code = started_body["user_code"]
    assert len(user_code) == 9 and user_code[4] == "-"

    created = await create_task_via_api(
        client, admin_headers, device_id="pair-0001"
    )

    # Pending pair requests cannot use the station API yet.
    blocked = await client.get(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}",
        headers={"X-Station-Key": token},
    )
    assert blocked.status_code == 401

    poll = await client.post(
        "/api/v1/station/pair/poll", json={"device_code": device_code}
    )
    assert poll.status_code == 200
    assert poll.json()["status"] == "pending"

    listed = await client.get(
        "/api/v1/admin/provisioning/stations", headers=admin_headers
    )
    assert listed.status_code == 200, listed.text
    pending = [s for s in listed.json() if s["station_id"] == station_id]
    assert pending and pending[0]["status"] == "pending"
    assert pending[0]["user_code"] == user_code
    assert "token_hash" not in pending[0]

    approved = await client.post(
        f"/api/v1/admin/provisioning/stations/{station_id}/approve",
        headers=admin_headers,
    )
    assert approved.status_code == 200, approved.text
    assert approved.json()["status"] == "active"
    assert approved.json()["user_code"] is None

    polled = await client.post(
        "/api/v1/station/pair/poll", json={"device_code": device_code}
    )
    assert polled.status_code == 200
    assert polled.json()["status"] == "approved"
    assert polled.json()["station_id"] == station_id

    allowed = await client.get(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}",
        headers={"X-Station-Key": token},
    )
    assert allowed.status_code == 200, allowed.text

    revoked = await client.post(
        f"/api/v1/admin/provisioning/stations/{station_id}/revoke",
        headers=admin_headers,
    )
    assert revoked.status_code == 200, revoked.text
    assert revoked.json()["status"] == "revoked"

    denied = await client.get(
        f"/api/v1/station/provisioning/tasks/{created['task_id']}",
        headers={"X-Station-Key": token},
    )
    assert denied.status_code == 401

    again = await client.post(
        f"/api/v1/admin/provisioning/stations/{station_id}/approve",
        headers=admin_headers,
    )
    assert again.status_code == 409


async def test_station_pairing_deny(client, admin_headers) -> None:
    token_hash = hashlib.sha256(b"denied-station-token").hexdigest()
    started = await client.post(
        "/api/v1/station/pair/start",
        json={"station_name": "temp-mac", "token_hash": token_hash},
    )
    assert started.status_code == 201, started.text
    body = started.json()

    denied = await client.post(
        f"/api/v1/admin/provisioning/stations/{body['pairing_id']}/deny",
        headers=admin_headers,
    )
    assert denied.status_code == 200, denied.text
    assert denied.json()["status"] == "denied"

    poll = await client.post(
        "/api/v1/station/pair/poll", json={"device_code": body["device_code"]}
    )
    assert poll.status_code == 200
    assert poll.json()["status"] == "denied"

    listed = await client.get(
        "/api/v1/admin/provisioning/stations", headers=admin_headers
    )
    ids = [station["station_id"] for station in listed.json()]
    assert body["pairing_id"] not in ids
