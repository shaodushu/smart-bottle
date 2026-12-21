from __future__ import annotations

from datetime import timedelta

import httpx
import pytest
from sqlalchemy import select, update

from app.core.time import utcnow
from app.db.models import AdminUser, EmailCode
from app.db.seed import ensure_admin_by_email, parse_admin_emails, seed_admins
from tests.conftest import (
    ADMIN_EMAIL,
    ADMIN_USER,
    ORIGIN,
    login,
    write_headers,
)


@pytest.fixture
def captured_codes(monkeypatch) -> list[dict]:
    sent: list[dict] = []

    async def fake_send(settings, to_email, code, purpose):
        sent.append({"email": to_email, "code": code, "purpose": purpose})
        return True

    monkeypatch.setattr("app.api.admin.auth.send_code_email", fake_send)
    return sent


async def request_code(client: httpx.AsyncClient, email: str) -> httpx.Response:
    return await client.post(
        "/api/v1/admin/auth/email-code",
        json={"email": email},
        headers={"Origin": ORIGIN},
    )


async def admin_login(client: httpx.AsyncClient, email: str, code: str) -> httpx.Response:
    return await client.post(
        "/api/v1/admin/auth/login",
        json={"email": email, "code": code},
        headers={"Origin": ORIGIN},
    )


async def _backdate_codes(app, email: str) -> None:
    async with app.state.session_factory() as session:
        await session.execute(
            update(EmailCode)
            .where(EmailCode.email == email, EmailCode.purpose == "admin_login")
            .values(created_at=utcnow() - timedelta(minutes=5))
        )
        await session.commit()


@pytest.mark.asyncio
async def test_health_and_login(client: httpx.AsyncClient, captured_codes) -> None:
    assert (await client.get("/healthz")).status_code == 200
    csrf = await login(client)
    assert csrf
    assert captured_codes[-1]["email"] == ADMIN_EMAIL
    assert captured_codes[-1]["purpose"] == "admin_login"

    me = await client.get("/api/v1/admin/auth/me")
    assert me.status_code == 200
    assert me.json()["user"]["username"] == ADMIN_USER
    assert me.json()["user"]["email"] == ADMIN_EMAIL
    assert me.json()["csrf_token"] == csrf

    stats = await client.get("/api/v1/admin/stats")
    assert stats.status_code == 200
    assert stats.json()["devices"]["total"] == 0


@pytest.mark.asyncio
async def test_email_code_rejects_bad_email_and_bad_origin(
    client: httpx.AsyncClient, captured_codes
) -> None:
    bad_email = await request_code(client, "not-an-email")
    assert bad_email.status_code == 422
    assert captured_codes == []

    bad_origin = await client.post(
        "/api/v1/admin/auth/email-code",
        json={"email": ADMIN_EMAIL},
        headers={"Origin": "http://evil.example"},
    )
    assert bad_origin.status_code == 403
    assert captured_codes == []


@pytest.mark.asyncio
async def test_unknown_email_gets_same_response_but_no_mail(
    client: httpx.AsyncClient, captured_codes
) -> None:
    response = await request_code(client, "stranger@test.dev")
    assert response.status_code == 200
    assert response.json()["expires_in_seconds"] > 0
    assert captured_codes == []

    with_code = await admin_login(client, "stranger@test.dev", "123456")
    assert with_code.status_code == 401
    assert (await client.get("/api/v1/admin/auth/me")).status_code == 401


@pytest.mark.asyncio
async def test_login_rejects_wrong_code_and_does_not_issue_cookie(
    client: httpx.AsyncClient, captured_codes
) -> None:
    requested = await request_code(client, ADMIN_EMAIL)
    assert requested.status_code == 200
    code = captured_codes[-1]["code"]
    wrong = "000000" if code != "000000" else "111111"

    response = await admin_login(client, ADMIN_EMAIL, wrong)
    assert response.status_code == 401
    assert (await client.get("/api/v1/admin/auth/me")).status_code == 401


@pytest.mark.asyncio
async def test_code_is_single_use_and_send_is_rate_limited(
    client: httpx.AsyncClient, app, captured_codes
) -> None:
    assert (await request_code(client, ADMIN_EMAIL)).status_code == 200
    code = captured_codes[-1]["code"]
    again = await request_code(client, ADMIN_EMAIL)
    assert again.status_code == 429

    first = await admin_login(client, ADMIN_EMAIL, code)
    assert first.status_code == 200
    # The second browser session must not be able to reuse the consumed code.
    reuse = await admin_login(client, ADMIN_EMAIL, code)
    assert reuse.status_code == 401


@pytest.mark.asyncio
async def test_login_locks_after_repeated_failures(
    client: httpx.AsyncClient, app, captured_codes
) -> None:
    for _ in range(5):
        await _backdate_codes(app, ADMIN_EMAIL)
        assert (await request_code(client, ADMIN_EMAIL)).status_code == 200
        code = captured_codes[-1]["code"]
        wrong = "000000" if code != "000000" else "111111"
        response = await admin_login(client, ADMIN_EMAIL, wrong)
        assert response.status_code == 401
    locked = await admin_login(client, ADMIN_EMAIL, "123456")
    assert locked.status_code == 429


@pytest.mark.asyncio
async def test_disabled_admin_cannot_request_code(
    client: httpx.AsyncClient, app, captured_codes
) -> None:
    async with app.state.session_factory() as session:
        user = await session.scalar(select(AdminUser).where(AdminUser.email == ADMIN_EMAIL))
        assert user is not None
        user.is_active = False
        await session.commit()

    response = await request_code(client, ADMIN_EMAIL)
    assert response.status_code == 200
    assert captured_codes == []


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


@pytest.mark.asyncio
async def test_additional_admins_can_login(
    client: httpx.AsyncClient, app, settings, captured_codes
) -> None:
    extra = "second-admin@test.dev"
    configured = settings.model_copy(
        update={"admin_emails": f" {extra.upper()} , , third-admin@test.dev,{extra}"}
    )
    async with app.state.session_factory() as session:
        await seed_admins(session, configured)

    csrf = await login(client, extra)
    assert csrf
    assert captured_codes[-1]["email"] == extra

    me = await client.get("/api/v1/admin/auth/me")
    assert me.status_code == 200
    assert me.json()["user"]["email"] == extra
    assert me.json()["user"]["username"] == "second-admin"
    assert me.json()["user"]["display_name"] == "second-admin"
    assert (await client.get("/api/v1/admin/stats")).status_code == 200


@pytest.mark.asyncio
async def test_seed_admins_is_idempotent_and_avoids_username_collisions(app, settings) -> None:
    configured = settings.model_copy(
        update={"admin_emails": "team@test.dev,team@example.com,team@test.dev"}
    )
    async with app.state.session_factory() as session:
        await seed_admins(session, configured)
        await seed_admins(session, configured)
        rows = (await session.scalars(select(AdminUser).order_by(AdminUser.id))).all()

    assert [row.email for row in rows] == [
        ADMIN_EMAIL,
        "team@test.dev",
        "team@example.com",
    ]
    assert [row.username for row in rows] == ["admin", "team", "team-2"]
    assert all(row.is_active for row in rows)


@pytest.mark.asyncio
async def test_ensure_admin_by_email_reactivates_and_unlocks(app) -> None:
    async with app.state.session_factory() as session:
        created, changed = await ensure_admin_by_email(session, "new@test.dev")
        assert changed is True
        assert created.is_active is True
        created.is_active = False
        created.failed_login_count = 5
        created.locked_until = utcnow() + timedelta(minutes=15)
        await session.commit()

        same, changed = await ensure_admin_by_email(session, "new@test.dev")
        assert changed is True
        assert same.id == created.id
        assert same.is_active is True
        assert same.failed_login_count == 0
        assert same.locked_until is None

        again, changed = await ensure_admin_by_email(session, "new@test.dev")
        assert changed is False
        assert again.id == created.id


def test_parse_admin_emails_normalizes_and_rejects_invalid() -> None:
    assert parse_admin_emails(" A@Test.dev,,a@test.dev , b@example.com ") == [
        "a@test.dev",
        "b@example.com",
    ]
    with pytest.raises(RuntimeError, match="ADMIN_EMAILS"):
        parse_admin_emails("not-an-email")
