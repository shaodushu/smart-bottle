from __future__ import annotations

from datetime import timedelta
from uuid import uuid4

import pytest
from sqlalchemy import select, update

from app.core.time import utcnow
from app.db.models import AppUser, EmailCode
from app.services import auth_service
from tests.conftest import FakeDispatcher, app_headers, device_online, message_handler


@pytest.fixture
def captured_codes(monkeypatch) -> list[dict]:
    """Intercept outgoing mail so tests can read the verification code."""
    sent: list[dict] = []

    async def fake_send(settings, to_email, code, purpose):
        sent.append({"email": to_email, "code": code, "purpose": purpose})
        return True

    monkeypatch.setattr("app.api.app.auth.send_code_email", fake_send)
    return sent


async def request_code(client, email: str):
    return await client.post(
        "/api/v1/app/auth/email-code", json={"email": email}
    )


async def login_with_code(client, email: str, code: str, status: int = 200):
    response = await client.post(
        "/api/v1/app/auth/login", json={"email": email, "code": code}
    )
    assert response.status_code == status, response.text
    return response


async def code_for(client, captured_codes, email: str) -> str:
    response = await request_code(client, email)
    assert response.status_code == 200, response.text
    return captured_codes[-1]["code"]


async def _backdate_codes(app, email: str) -> None:
    """Skip the 60s cooldown when a test needs a second code."""
    async with app.state.session_factory() as session:
        await session.execute(
            update(EmailCode)
            .where(EmailCode.email == email)
            .values(created_at=utcnow() - timedelta(minutes=5))
        )
        await session.commit()


@pytest.mark.asyncio
async def test_code_login_auto_registers_and_reuses_account(
    client, app, captured_codes
) -> None:
    email = "newbie@test.dev"
    code = await code_for(client, captured_codes, email)
    assert captured_codes[0] == {
        "email": email,
        "code": code,
        "purpose": "login",
    }

    await login_with_code(client, email.upper(), "000000", status=422)

    created = await login_with_code(client, email.upper(), code)
    body = created.json()
    assert body["is_new_user"] is True
    assert body["user"]["email"] == email
    assert body["user"]["display_name"]
    assert body["user"]["avatar"]
    assert body["token"]
    assert body["mqtt"] is None  # mqtt disabled in tests
    user_id = body["user"]["id"]

    headers = app_headers(body["token"])
    me = await client.get("/api/v1/app/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["user"]["email"] == email

    # A later code login logs into the same account instead of creating another.
    await _backdate_codes(app, email)
    again = await login_with_code(client, email, await code_for(client, captured_codes, email))
    assert again.json()["is_new_user"] is False
    assert again.json()["user"]["id"] == user_id

    logged_out = await client.post("/api/v1/app/auth/logout", headers=headers)
    assert logged_out.status_code == 204
    assert (await client.get("/api/v1/app/auth/me", headers=headers)).status_code == 401


@pytest.mark.asyncio
async def test_code_is_single_use_and_rate_limited(client, captured_codes) -> None:
    email = "rate@test.dev"
    code = await code_for(client, captured_codes, email)

    again = await request_code(client, email)
    assert again.status_code == 429

    await login_with_code(client, email, code)
    reused = await login_with_code(client, email, code, status=422)
    assert "验证码无效或已过期" in reused.json()["detail"]


@pytest.mark.asyncio
async def test_codes_are_bound_to_the_requested_email(client, captured_codes) -> None:
    code = await code_for(client, captured_codes, "owner-code@test.dev")
    await login_with_code(client, "someone-else@test.dev", code, status=422)


@pytest.mark.asyncio
async def test_disabled_account_cannot_login(client, app, captured_codes) -> None:
    email = "disabled@test.dev"
    await login_with_code(client, email, await code_for(client, captured_codes, email))

    async with app.state.session_factory() as session:
        user = await session.scalar(select(AppUser).where(AppUser.email == email))
        assert user is not None
        user.is_active = False
        await session.commit()

    await _backdate_codes(app, email)
    code = await code_for(client, captured_codes, email)
    blocked = await login_with_code(client, email, code, status=403)
    assert "已被禁用" in blocked.json()["detail"]


@pytest.mark.asyncio
async def test_backfill_profiles_fills_legacy_accounts(app) -> None:
    async with app.state.session_factory() as session:
        legacy = AppUser(
            id=str(uuid4()),
            email="legacy@test.dev",
            password_hash="",
            display_name="",
            avatar="",
        )
        session.add(legacy)
        await session.commit()

        assert await auth_service.backfill_profiles(session) >= 1
        await session.refresh(legacy)
        assert legacy.display_name
        assert legacy.avatar


@pytest.mark.asyncio
async def test_bind_flow_requires_owner_and_bind_code(client, app, captured_codes) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")

    async with app.state.session_factory() as session:
        from app.db.models import Device

        device = await session.scalar(select(Device).where(Device.id == "sim-dock-01"))
        assert device is not None and device.bind_code
        bind_code = device.bind_code

    created = await login_with_code(
        client, "binder@test.dev", await code_for(client, captured_codes, "binder@test.dev")
    )
    headers = app_headers(created.json()["token"])

    assert (await client.get("/api/v1/app/devices", headers=headers)).json() == []

    wrong_code = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "sim-dock-01", "bind_code": "aaaa-bbbb-cccc"},
        headers=headers,
    )
    assert wrong_code.status_code == 404
    assert "绑定码错误" in wrong_code.json()["detail"]

    bound = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "sim-dock-01", "bind_code": bind_code},
        headers=headers,
    )
    assert bound.status_code == 200, bound.text
    assert bound.json()["id"] == "sim-dock-01"

    listed = await client.get("/api/v1/app/devices", headers=headers)
    assert [item["id"] for item in listed.json()] == ["sim-dock-01"]

    # A different account cannot claim the same device.
    other = await login_with_code(
        client, "thief@test.dev", await code_for(client, captured_codes, "thief@test.dev")
    )
    other_headers = app_headers(other.json()["token"])
    stolen = await client.post(
        "/api/v1/app/devices/bind",
        json={"device_id": "sim-dock-01", "bind_code": bind_code},
        headers=other_headers,
    )
    assert stolen.status_code in (404, 409)

    unbound = await client.delete("/api/v1/app/devices/sim-dock-01", headers=headers)
    assert unbound.status_code == 204
    assert (await client.get("/api/v1/app/devices", headers=headers)).json() == []
