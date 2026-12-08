from __future__ import annotations

import pytest

from tests.conftest import FakeDispatcher, app_headers, device_online, message_handler

EMAIL = "newbie@test.dev"
PASSWORD = "first-password-1"
NEW_PASSWORD = "second-password-2"


@pytest.fixture
def captured_codes(monkeypatch) -> list[dict]:
    """Intercept outgoing mail so tests can read the verification code."""
    sent: list[dict] = []

    async def fake_send(settings, to_email, code, purpose):
        sent.append({"email": to_email, "code": code, "purpose": purpose})
        return True

    monkeypatch.setattr("app.api.app.auth.send_code_email", fake_send)
    return sent


async def request_code(client, email: str, purpose: str = "register"):
    return await client.post(
        "/api/v1/app/auth/email-code", json={"email": email, "purpose": purpose}
    )


@pytest.mark.asyncio
async def test_register_login_and_me(client, captured_codes) -> None:
    code_response = await request_code(client, EMAIL)
    assert code_response.status_code == 200, code_response.text
    assert captured_codes and captured_codes[0]["email"] == EMAIL

    bad = await client.post(
        "/api/v1/app/auth/register",
        json={"email": EMAIL, "code": "000000", "password": PASSWORD},
    )
    assert bad.status_code == 422

    registered = await client.post(
        "/api/v1/app/auth/register",
        json={
            "email": EMAIL.upper(),
            "code": captured_codes[0]["code"],
            "password": PASSWORD,
            "display_name": "小鱼",
        },
    )
    assert registered.status_code == 201, registered.text
    body = registered.json()
    assert body["user"]["email"] == EMAIL
    assert body["user"]["display_name"] == "小鱼"
    assert body["token"]
    assert body["mqtt"] is None  # mqtt disabled in tests

    headers = app_headers(body["token"])
    me = await client.get("/api/v1/app/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["user"]["email"] == EMAIL

    patched = await client.patch(
        "/api/v1/app/auth/me", json={"display_name": "新名字"}, headers=headers
    )
    assert patched.status_code == 200
    assert patched.json()["user"]["display_name"] == "新名字"

    logged_in = await client.post(
        "/api/v1/app/auth/login", json={"email": EMAIL, "password": PASSWORD}
    )
    assert logged_in.status_code == 200, logged_in.text
    assert logged_in.json()["user"]["display_name"] == "新名字"

    wrong = await client.post(
        "/api/v1/app/auth/login", json={"email": EMAIL, "password": "nope-nope-nope"}
    )
    assert wrong.status_code == 401
    assert "邮箱或密码错误" in wrong.json()["detail"]

    logged_out = await client.post("/api/v1/app/auth/logout", headers=headers)
    assert logged_out.status_code == 204
    after = await client.get("/api/v1/app/auth/me", headers=headers)
    assert after.status_code == 401


@pytest.mark.asyncio
async def test_email_code_is_single_use_and_rate_limited(client, captured_codes) -> None:
    first = await request_code(client, "rate@test.dev")
    assert first.status_code == 200
    again = await request_code(client, "rate@test.dev")
    assert again.status_code == 429

    registered = await client.post(
        "/api/v1/app/auth/register",
        json={
            "email": "rate@test.dev",
            "code": captured_codes[0]["code"],
            "password": PASSWORD,
        },
    )
    assert registered.status_code == 201

    duplicate = await request_code(client, "rate@test.dev")
    assert duplicate.status_code == 409


@pytest.mark.asyncio
async def test_reset_password_hides_unknown_accounts(client, captured_codes) -> None:
    unknown = await request_code(client, "ghost@test.dev", "reset")
    assert unknown.status_code == 200
    # No mail for unknown accounts, but the response looks identical.
    assert captured_codes == []

    registered = await client.post(
        "/api/v1/app/auth/register",
        json={
            "email": "reset@test.dev",
            "code": (
                await _code_for(client, captured_codes, "reset@test.dev", "register")
            ),
            "password": PASSWORD,
        },
    )
    assert registered.status_code == 201
    old_token = registered.json()["token"]

    assert (await request_code(client, "reset@test.dev", "reset")).status_code == 200
    reset_code = next(c["code"] for c in captured_codes if c["purpose"] == "reset")
    reset = await client.post(
        "/api/v1/app/auth/password/reset",
        json={"email": "reset@test.dev", "code": reset_code, "new_password": NEW_PASSWORD},
    )
    assert reset.status_code == 200, reset.text

    # Every earlier session is revoked.
    stale = await client.get("/api/v1/app/auth/me", headers=app_headers(old_token))
    assert stale.status_code == 401

    relogin = await client.post(
        "/api/v1/app/auth/login",
        json={"email": "reset@test.dev", "password": NEW_PASSWORD},
    )
    assert relogin.status_code == 200


async def _code_for(client, captured_codes, email: str, purpose: str) -> str:
    response = await request_code(client, email, purpose)
    assert response.status_code == 200, response.text
    return captured_codes[-1]["code"]


@pytest.mark.asyncio
async def test_change_password_keeps_current_session(client, captured_codes) -> None:
    registered = await client.post(
        "/api/v1/app/auth/register",
        json={
            "email": "change@test.dev",
            "code": await _code_for(client, captured_codes, "change@test.dev", "register"),
            "password": PASSWORD,
        },
    )
    assert registered.status_code == 201, registered.text
    headers = app_headers(registered.json()["token"])

    second = await client.post(
        "/api/v1/app/auth/login", json={"email": "change@test.dev", "password": PASSWORD}
    )
    other_headers = app_headers(second.json()["token"])

    wrong = await client.post(
        "/api/v1/app/auth/password",
        json={"old_password": "bad-bad-bad", "new_password": NEW_PASSWORD},
        headers=headers,
    )
    assert wrong.status_code == 422

    changed = await client.post(
        "/api/v1/app/auth/password",
        json={"old_password": PASSWORD, "new_password": NEW_PASSWORD},
        headers=headers,
    )
    assert changed.status_code == 200, changed.text
    assert (await client.get("/api/v1/app/auth/me", headers=headers)).status_code == 200
    assert (
        await client.get("/api/v1/app/auth/me", headers=other_headers)
    ).status_code == 401


@pytest.mark.asyncio
async def test_login_lockout_after_repeated_failures(client, captured_codes) -> None:
    await client.post(
        "/api/v1/app/auth/register",
        json={
            "email": "lock@test.dev",
            "code": await _code_for(client, captured_codes, "lock@test.dev", "register"),
            "password": PASSWORD,
        },
    )
    for _ in range(5):
        response = await client.post(
            "/api/v1/app/auth/login", json={"email": "lock@test.dev", "password": "wrong-pass"}
        )
        assert response.status_code == 401
    locked = await client.post(
        "/api/v1/app/auth/login", json={"email": "lock@test.dev", "password": PASSWORD}
    )
    assert locked.status_code == 429


@pytest.mark.asyncio
async def test_bind_flow_requires_owner_and_bind_code(client, app, captured_codes) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")

    async with app.state.session_factory() as session:
        from sqlalchemy import select

        from app.db.models import Device

        device = await session.scalar(select(Device).where(Device.id == "sim-dock-01"))
        assert device is not None and device.bind_code
        bind_code = device.bind_code

    registered = await client.post(
        "/api/v1/app/auth/register",
        json={
            "email": "binder@test.dev",
            "code": await _code_for(client, captured_codes, "binder@test.dev", "register"),
            "password": PASSWORD,
        },
    )
    headers = app_headers(registered.json()["token"])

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
    other = await client.post(
        "/api/v1/app/auth/register",
        json={
            "email": "thief@test.dev",
            "code": await _code_for(client, captured_codes, "thief@test.dev", "register"),
            "password": PASSWORD,
        },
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
