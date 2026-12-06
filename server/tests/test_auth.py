from __future__ import annotations

import httpx
import pytest

from tests.conftest import (
    ADMIN_PASSWORD,
    ADMIN_USER,
    ORIGIN,
    login,
    write_headers,
)


@pytest.mark.asyncio
async def test_health_and_login(client: httpx.AsyncClient) -> None:
    assert (await client.get("/healthz")).status_code == 200
    csrf = await login(client)
    assert csrf

    me = await client.get("/api/v1/admin/auth/me")
    assert me.status_code == 200
    assert me.json()["user"]["username"] == ADMIN_USER
    assert me.json()["csrf_token"] == csrf

    stats = await client.get("/api/v1/admin/stats")
    assert stats.status_code == 200
    assert stats.json()["devices"]["total"] == 0


@pytest.mark.asyncio
async def test_login_rejects_bad_password(client: httpx.AsyncClient) -> None:
    response = await client.post(
        "/api/v1/admin/auth/login",
        json={"username": ADMIN_USER, "password": "wrong-password"},
        headers={"Origin": ORIGIN},
    )
    assert response.status_code == 401
    assert (await client.get("/api/v1/admin/auth/me")).status_code == 401


@pytest.mark.asyncio
async def test_login_locks_after_repeated_failures(client: httpx.AsyncClient) -> None:
    for _ in range(5):
        response = await client.post(
            "/api/v1/admin/auth/login",
            json={"username": ADMIN_USER, "password": "wrong-password"},
            headers={"Origin": ORIGIN},
        )
        assert response.status_code == 401
    locked = await client.post(
        "/api/v1/admin/auth/login",
        json={"username": ADMIN_USER, "password": ADMIN_PASSWORD},
        headers={"Origin": ORIGIN},
    )
    assert locked.status_code == 429


@pytest.mark.asyncio
async def test_admin_api_requires_cookie(client: httpx.AsyncClient) -> None:
    assert (await client.get("/api/v1/admin/devices")).status_code == 401
    assert (await client.get("/api/v1/admin/stats")).status_code == 401


@pytest.mark.asyncio
async def test_csrf_and_origin_are_enforced(client: httpx.AsyncClient) -> None:
    csrf = await login(client)
    bad_origin = await client.post(
        "/api/v1/admin/firmwares",
        files={"file": ("fw.bin", b"\xe9test")},
        data={"model": "desk-dock-s3", "version": "1.0.1"},
        headers={"Origin": "http://evil.example", "X-CSRF-Token": csrf},
    )
    assert bad_origin.status_code == 403

    no_csrf = await client.post(
        "/api/v1/admin/firmwares",
        files={"file": ("fw.bin", b"\xe9test")},
        data={"model": "desk-dock-s3", "version": "1.0.1"},
        headers={"Origin": ORIGIN},
    )
    assert no_csrf.status_code == 403

    wrong_csrf = await client.post(
        "/api/v1/admin/firmwares",
        files={"file": ("fw.bin", b"\xe9test")},
        data={"model": "desk-dock-s3", "version": "1.0.1"},
        headers={"Origin": ORIGIN, "X-CSRF-Token": "nope"},
    )
    assert wrong_csrf.status_code == 403


@pytest.mark.asyncio
async def test_logout_revokes_session(client: httpx.AsyncClient) -> None:
    csrf = await login(client)
    response = await client.post(
        "/api/v1/admin/auth/logout",
        headers=write_headers(csrf),
    )
    assert response.status_code == 204
    assert (await client.get("/api/v1/admin/auth/me")).status_code == 401
