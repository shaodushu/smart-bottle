from __future__ import annotations

import pytest
from sqlalchemy import select

from app.db.models import Device, DeviceEvent
from tests.conftest import (
    FakeDispatcher,
    app_headers,
    create_app_user,
    device_online,
    message_handler,
)

PASSWORD = "binding-password-1"


async def register(client, captured_codes, email: str) -> dict[str, str]:
    response = await client.post(
        "/api/v1/app/auth/email-code", json={"email": email, "purpose": "register"}
    )
    assert response.status_code == 200, response.text
    code = captured_codes[-1]["code"]
    registered = await client.post(
        "/api/v1/app/auth/register",
        json={"email": email, "code": code, "password": PASSWORD},
    )
    assert registered.status_code == 201, registered.text
    return app_headers(registered.json()["token"])


@pytest.fixture
def captured_codes(monkeypatch) -> list[dict]:
    sent: list[dict] = []

    async def fake_send(settings, to_email, code, purpose):
        sent.append({"email": to_email, "code": code, "purpose": purpose})
        return True

    monkeypatch.setattr("app.api.app.auth.send_code_email", fake_send)
    return sent


async def _bind_code(app, device_id: str = "sim-dock-01") -> str:
    async with app.state.session_factory() as session:
        device = await session.scalar(select(Device).where(Device.id == device_id))
        assert device is not None and device.bind_code
        return device.bind_code


@pytest.mark.asyncio
async def test_bind_unbind_rotates_code_and_audits(client, app, captured_codes) -> None:
    await device_online(message_handler(app, FakeDispatcher()), "sim-dock-01")
    first_code = await _bind_code(app)
    headers = await register(client, captured_codes, "b1@test.dev")

    bound = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "sim-dock-01", "bind_code": first_code},
        headers=headers,
    )
    assert bound.status_code == 200, bound.text
    assert bound.json()["id"] == "sim-dock-01"

    rotated = await _bind_code(app)
    assert rotated != first_code

    # Same account re-binding is idempotent even with a stale code.
    again = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "sim-dock-01", "bind_code": "whatever-else"},
        headers=headers,
    )
    assert again.status_code == 200
    assert again.json()["id"] == "sim-dock-01"

    async with app.state.session_factory() as session:
        events = list(
            (
                await session.execute(
                    select(DeviceEvent.type).where(DeviceEvent.device_id == "sim-dock-01")
                )
            ).scalars()
        )
    assert "bound" in events

    unbound = await client.delete("/api/v1/app/devices/sim-dock-01", headers=headers)
    assert unbound.status_code == 204
    assert (await _bind_code(app)) != rotated

    async with app.state.session_factory() as session:
        events = list(
            (
                await session.execute(
                    select(DeviceEvent.type).where(DeviceEvent.device_id == "sim-dock-01")
                )
            ).scalars()
        )
    assert "unbound" in events

    async with app.state.session_factory() as session:
        assert await session.get(Device, "sim-dock-01") is not None


@pytest.mark.asyncio
async def test_binding_separates_accounts(client, app, captured_codes) -> None:
    await device_online(message_handler(app, FakeDispatcher()), "sim-dock-01")
    code = await _bind_code(app)

    alice = await register(client, captured_codes, "alice@test.dev")
    bound = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "sim-dock-01", "bind_code": code},
        headers=alice,
    )
    assert bound.status_code == 200, bound.text

    # A second account cannot bind, and cannot read the device either.
    bob = await register(client, captured_codes, "bob@test.dev")
    taken = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "sim-dock-01", "bind_code": await _bind_code(app)},
        headers=bob,
    )
    assert taken.status_code == 409
    assert "已被其他账号绑定" in taken.json()["detail"]
    assert (await client.get("/api/v1/app/devices", headers=bob)).json() == []
    assert (await client.get("/api/v1/app/devices/sim-dock-01", headers=bob)).status_code == 404

    # Alice still owns it.
    assert [
        item["id"] for item in (await client.get("/api/v1/app/devices", headers=alice)).json()
    ] == ["sim-dock-01"]


@pytest.mark.asyncio
async def test_unbinding_someone_elses_device_is_404(client, app, captured_codes) -> None:
    await device_online(message_handler(app, FakeDispatcher()), "sim-dock-01")
    _user, _token = await create_app_user(app, device_id="sim-dock-01")
    stranger = await register(client, captured_codes, "stranger@test.dev")

    response = await client.delete("/api/v1/app/devices/sim-dock-01", headers=stranger)
    assert response.status_code == 404
    assert "未绑定" in response.json()["detail"]


@pytest.mark.asyncio
async def test_unknown_device_bind_is_404(client, app, captured_codes) -> None:
    headers = await register(client, captured_codes, "nobody@test.dev")
    response = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "ghost-device", "bind_code": "aaaaaaaaaaaa"},
        headers=headers,
    )
    assert response.status_code == 404
