from __future__ import annotations

from datetime import timedelta
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    AuthContext,
    check_origin,
    get_session,
    get_settings_dep,
    require_admin,
    require_csrf,
)
from app.core.config import Settings
from app.core.security import (
    generate_csrf_token,
    generate_session_token,
    hash_session_token,
)
from app.core.time import utcnow
from app.db.models import AdminSession, AdminUser
from app.schemas.auth import AdminEmailCodeIn, AdminEmailCodeOut, AuthOut, LoginRequest, UserOut
from app.services import auth_service
from app.services.audit_service import add_audit
from app.services.email_service import send_code_email

router = APIRouter(prefix="/api/v1/admin/auth", tags=["admin-auth"])

ADMIN_LOGIN_PURPOSE = "admin_login"


def _auth_out(user: AdminUser, session: AdminSession) -> AuthOut:
    return AuthOut(
        user=UserOut(
            id=user.id,
            username=user.username,
            email=user.email,
            display_name=user.display_name,
        ),
        csrf_token=session.csrf_token,
        expires_at=session.expires_at,
    )


async def _active_admin_by_email(session: AsyncSession, email: str) -> AdminUser | None:
    return await session.scalar(
        select(AdminUser)
        .where(AdminUser.email == email, AdminUser.is_active.is_(True))
        .order_by(AdminUser.id)
        .limit(1)
    )


@router.post("/email-code", response_model=AdminEmailCodeOut)
async def request_email_code(
    payload: AdminEmailCodeIn,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AdminEmailCodeOut:
    """Send a one-time admin login code.

    The response is identical for known and unknown emails so the endpoint
    cannot be used to enumerate the administrator mailbox.
    """
    check_origin(request, settings)
    email = auth_service.normalize_email(payload.email)
    client_ip = request.client.host if request.client else None
    # Other admin emails get the same 200 + rate limit behavior; only active
    # administrators actually receive the mail.
    code = await auth_service.issue_email_code(
        session, settings, email, ADMIN_LOGIN_PURPOSE, client_ip
    )
    if await _active_admin_by_email(session, email) is not None:
        await send_code_email(settings, email, code, ADMIN_LOGIN_PURPOSE)
    return AdminEmailCodeOut(expires_in_seconds=settings.email_code_ttl_seconds)


@router.post("/login", response_model=AuthOut)
async def login(
    payload: LoginRequest,
    request: Request,
    response: Response,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AuthOut:
    check_origin(request, settings)
    email = auth_service.normalize_email(payload.email)
    user = await _active_admin_by_email(session, email)
    now = utcnow()
    client_ip = request.client.host if request.client else None
    user_agent = request.headers.get("user-agent", "")[:256] or None

    if user is not None and user.locked_until is not None and user.locked_until > now:
        raise HTTPException(status_code=429, detail="登录失败次数过多，请稍后再试")

    ok = await auth_service.verify_email_code(
        session, settings, email, ADMIN_LOGIN_PURPOSE, payload.code
    )
    if not ok or user is None:
        if user is not None:
            user.failed_login_count += 1
            if user.failed_login_count >= settings.login_max_failures:
                user.locked_until = now + timedelta(minutes=settings.login_lock_minutes)
                user.failed_login_count = 0
        add_audit(
            session,
            actor_user_id=user.id if user is not None else None,
            actor_username=user.username if user is not None else email,
            action="login_failed",
            ip_address=client_ip,
            user_agent=user_agent,
        )
        await session.commit()
        raise HTTPException(status_code=401, detail="验证码无效或已过期")

    user.failed_login_count = 0
    user.locked_until = None
    user.last_login_at = now
    token = generate_session_token()
    admin_session = AdminSession(
        id=str(uuid4()),
        user_id=user.id,
        token_hash=hash_session_token(token),
        csrf_token=generate_csrf_token(),
        expires_at=now + timedelta(hours=settings.session_ttl_hours),
        ip_address=client_ip,
        user_agent=user_agent,
    )
    session.add(admin_session)
    add_audit(
        session,
        actor_user_id=user.id,
        actor_username=user.username,
        action="login_success",
        ip_address=client_ip,
        user_agent=user_agent,
    )
    await session.commit()
    await session.refresh(admin_session)

    response.set_cookie(
        key=settings.cookie_name,
        value=token,
        max_age=settings.session_ttl_hours * 3600,
        httponly=True,
        samesite="lax",
        secure=settings.cookie_secure,
        path="/",
    )
    return _auth_out(user, admin_session)


@router.post("/logout", status_code=204)
async def logout(
    response: Response,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> Response:
    auth.session.revoked_at = utcnow()
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="logout",
    )
    await session.commit()
    response.delete_cookie(auth.settings.cookie_name, path="/")
    response.status_code = 204
    return response


@router.get("/me", response_model=AuthOut)
async def me(auth: AuthContext = Depends(require_admin)) -> AuthOut:
    return _auth_out(auth.user, auth.session)
