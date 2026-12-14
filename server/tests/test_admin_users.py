from __future__ import annotations

from datetime import timedelta

import pytest
from sqlalchemy import update

from app.core.time import utcnow
from app.db.models import AppUser, EmailCode, UserDevice
from tests.conftest import (
    APP_USER_EMAIL,
    FakeDispatcher,
    create_app_user,
    device_online,
    login,
    message_handler,
    write_headers,
)


@pytest.fixture
async def admin_headers(client) -> dict[str, str]:
    return write_headers(await login(client))


@pytest.fixture
def captured_codes(monkeypatch) -> list[dict]:
    sent: list[dict] = []

    async def fake_send(settings, to_email, code, purpose):
        sent.append({"email": to_email, "code": code, "purpose": purpose})
        return True

    monkeypatch.setattr("app.api.app.auth.send_code_email", fake_send)
    return sent


async def code_login(client, captured_codes, email: str):
    await client.post("/api/v1/app/auth/email-code", json={"email": email})
    code = captured_codes[-1]["code"]
    return await client.post(
        "/api/v1/app/auth/login", json={"email": email, "code": code}
    )


async def _backdate_codes(app, email: str) -> None:
    async with app.state.session_factory() as session:
        await session.execute(
            update(EmailCode)
            .where(EmailCode.email == email)
            .values(created_at=utcnow() - timedelta(minutes=5))
        )
        await session.commit()


@pytest.mark.asyncio
async def test_admin_lists_and_filters_users(client, app, admin_headers) -> None:
    await create_app_user(app)
    await create_app_user(app, email="second@test.dev", display_name="第二位")

    listing = await client.get("/api/v1/admin/users", headers=admin_headers)
    assert listing.status_code == 200, listing.text
    body = listing.json()
    assert body["total"] == 2
    emails = {item["email"] for item in body["items"]}
    assert emails == {APP_USER_EMAIL, "second@test.dev"}

    filtered = await client.get(
        "/api/v1/admin/users", params={"q": "第二位"}, headers=admin_headers
    )
    assert filtered.json()["total"] == 1
    assert filtered.json()["items"][0]["email"] == "second@test.dev"


@pytest.mark.asyncio
async def test_admin_user_detail_includes_bindings(client, app, admin_headers) -> None:
    await device_online(message_handler(app, FakeDispatcher()), "sim-dock-01")
    user, _ = await create_app_user(app, device_id="sim-dock-01")

    detail = await client.get(f"/api/v1/admin/users/{user.id}", headers=admin_headers)
    assert detail.status_code == 200, detail.text
    body = detail.json()
    assert body["email"] == APP_USER_EMAIL
    assert body["device_count"] == 1
    assert body["bindings"][0]["device_id"] == "sim-dock-01"
    assert body["active_sessions"] == 1

    missing = await client.get("/api/v1/admin/users/nope", headers=admin_headers)
    assert missing.status_code == 404


@pytest.mark.asyncio
async def test_admin_disable_enable_and_revoke_sessions(
    client, app, admin_headers, captured_codes
) -> None:
    user, token = await create_app_user(app)
    user_headers = {"Authorization": f"Bearer {token}"}
    assert (await client.get("/api/v1/app/auth/me", headers=user_headers)).status_code == 200

    disabled = await client.post(
        f"/api/v1/admin/users/{user.id}/disable", headers=admin_headers
    )
    assert disabled.status_code == 200, disabled.text
    assert disabled.json()["is_active"] is False
    # The old session dies immediately and the account can no longer log in.
    assert (await client.get("/api/v1/app/auth/me", headers=user_headers)).status_code == 401

    blocked = await code_login(client, captured_codes, APP_USER_EMAIL)
    assert blocked.status_code == 403

    enabled = await client.post(
        f"/api/v1/admin/users/{user.id}/enable", headers=admin_headers
    )
    assert enabled.status_code == 200
    assert enabled.json()["is_active"] is True

    await _backdate_codes(app, APP_USER_EMAIL)
    allowed = await code_login(client, captured_codes, APP_USER_EMAIL)
    assert allowed.status_code == 200, allowed.text

    revoked = await client.post(
        f"/api/v1/admin/users/{user.id}/sessions/revoke", headers=admin_headers
    )
    assert revoked.status_code == 200
    fresh = {"Authorization": f"Bearer {allowed.json()['token']}"}
    assert (await client.get("/api/v1/app/auth/me", headers=fresh)).status_code == 401


@pytest.mark.asyncio
async def test_admin_unbind_device_rotates_code(client, app, admin_headers) -> None:
    await device_online(message_handler(app, FakeDispatcher()), "sim-dock-01")
    user, _ = await create_app_user(app, device_id="sim-dock-01")

    async with app.state.session_factory() as session:
        from sqlalchemy import select

        from app.db.models import Device

        device = await session.scalar(select(Device).where(Device.id == "sim-dock-01"))
        assert device is not None
        old_code = device.bind_code

    response = await client.post(
        f"/api/v1/admin/users/{user.id}/devices/sim-dock-01/unbind", headers=admin_headers
    )
    assert response.status_code == 200, response.text

    async with app.state.session_factory() as session:
        assert await session.get(UserDevice, (user.id, "sim-dock-01")) is None
        device = await session.scalar(select(Device).where(Device.id == "sim-dock-01"))
        assert device is not None
        assert device.bind_code != old_code

    again = await client.post(
        f"/api/v1/admin/users/{user.id}/devices/sim-dock-01/unbind", headers=admin_headers
    )
    assert again.status_code == 404


@pytest.mark.asyncio
async def test_admin_device_detail_exposes_owner_and_bind_code(client, app, admin_headers) -> None:
    await device_online(message_handler(app, FakeDispatcher()), "sim-dock-01")
    user, _ = await create_app_user(app, device_id="sim-dock-01")

    detail = await client.get("/api/v1/admin/devices/sim-dock-01", headers=admin_headers)
    assert detail.status_code == 200, detail.text
    body = detail.json()
    assert body["owner"]["email"] == APP_USER_EMAIL
    assert body["bind_code"]
    assert body["bind_code_set_at"]

    rotated = await client.post(
        "/api/v1/admin/devices/sim-dock-01/bind-code", headers=admin_headers
    )
    assert rotated.status_code == 200, rotated.text
    assert rotated.json()["bind_code"] != body["bind_code"]


@pytest.mark.asyncio
async def test_admin_users_requires_admin(client, app) -> None:
    response = await client.get("/api/v1/admin/users")
    assert response.status_code == 401


@pytest.mark.asyncio
async def test_admin_user_write_requires_csrf(client, app) -> None:
    user, _ = await create_app_user(app)
    await login(client)  # cookie present, but no CSRF header
    response = await client.post(f"/api/v1/admin/users/{user.id}/disable")
    assert response.status_code == 403
    async with app.state.session_factory() as session:
        assert await session.get(AppUser, user.id) is not None
