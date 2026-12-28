from __future__ import annotations

import pytest
from sqlalchemy import select

from app.db.models import UserWifiConfig
from tests.conftest import app_headers, create_app_user


@pytest.mark.asyncio
async def test_saved_wifi_is_encrypted_and_user_scoped(client, app) -> None:
    _, token_a = await create_app_user(app, email="wifi-a@local.dev")
    _, token_b = await create_app_user(app, email="wifi-b@local.dev")
    headers_a = app_headers(token_a)
    headers_b = app_headers(token_b)

    unauth = await client.get("/api/v1/app/wifi/saved")
    assert unauth.status_code == 401

    put = await client.put(
        "/api/v1/app/wifi/saved",
        headers=headers_a,
        json={"ssid": "Home WiFi", "password": "super-secret-pass"},
    )
    assert put.status_code == 200, put.text
    assert put.json()["ssid"] == "Home WiFi"
    assert put.json()["password"] == "super-secret-pass"

    async with app.state.session_factory() as session:
        rows = (await session.execute(select(UserWifiConfig))).scalars().all()
        assert len(rows) == 1
        row = rows[0]
        assert row.ssid == "Home WiFi"
        assert row.password_encrypted.startswith("v1:")
        assert "super-secret-pass" not in row.password_encrypted
        assert row.password_encrypted != "super-secret-pass"

    owner = await client.get("/api/v1/app/wifi/saved", headers=headers_a)
    assert owner.status_code == 200, owner.text
    assert owner.json()[0]["ssid"] == "Home WiFi"
    assert owner.json()[0]["password"] == "super-secret-pass"

    other = await client.get("/api/v1/app/wifi/saved", headers=headers_b)
    assert other.status_code == 200
    assert other.json() == []

    # Same account + same SSID is an upsert, not a duplicate.
    put2 = await client.put(
        "/api/v1/app/wifi/saved",
        headers=headers_a,
        json={"ssid": "Home WiFi", "password": "new-password"},
    )
    assert put2.status_code == 200, put2.text
    async with app.state.session_factory() as session:
        rows = (await session.execute(select(UserWifiConfig))).scalars().all()
        assert len(rows) == 1
        assert rows[0].password_encrypted != put.json()["password"]
    owner2 = await client.get("/api/v1/app/wifi/saved", headers=headers_a)
    assert owner2.json()[0]["password"] == "new-password"

    # Another account can keep the same SSID with its own password.
    put_b = await client.put(
        "/api/v1/app/wifi/saved",
        headers=headers_b,
        json={"ssid": "Home WiFi", "password": "b-password"},
    )
    assert put_b.status_code == 200, put_b.text
    other2 = await client.get("/api/v1/app/wifi/saved", headers=headers_b)
    assert other2.json()[0]["password"] == "b-password"


@pytest.mark.asyncio
async def test_saved_wifi_rejects_empty_ssid(client, app) -> None:
    _, token = await create_app_user(app, email="wifi-empty@local.dev")
    resp = await client.put(
        "/api/v1/app/wifi/saved",
        headers=app_headers(token),
        json={"ssid": "   ", "password": "pass"},
    )
    assert resp.status_code == 422
