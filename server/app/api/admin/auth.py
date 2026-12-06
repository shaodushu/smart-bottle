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
    verify_password,
)
from app.core.time import utcnow
from app.db.models import AdminSession, AdminUser
from app.schemas.auth import AuthOut, LoginRequest, UserOut
from app.services.audit_service import add_audit

router = APIRouter(prefix="/api/v1/admin/auth", tags=["admin-auth"])


def _auth_out(user: AdminUser, session: AdminSession) -> AuthOut:
    return AuthOut(
        user=UserOut(id=user.id, username=user.username, display_name=user.display_name),
        csrf_token=session.csrf_token,
        expires_at=session.expires_at,
    )


@router.post("/login", response_model=AuthOut)
async def login(
    payload: LoginRequest,
    request: Request,
    response: Response,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AuthOut:
    check_origin(request, settings)
    username = payload.username.strip().lower()
    user = await session.scalar(select(AdminUser).where(AdminUser.username == username))
    now = utcnow()
    client_ip = request.client.host if request.client else None
    user_agent = request.headers.get("user-agent", "")[:256] or None

    if user is not None and user.locked_until is not None and user.locked_until > now:
        raise HTTPException(status_code=429, detail="登录失败次数过多，请稍后再试")

    if user is None or not verify_password(payload.password, user.password_hash):
        if user is not None:
            user.failed_login_count += 1
            if user.failed_login_count >= settings.login_max_failures:
                user.locked_until = now + timedelta(minutes=settings.login_lock_minutes)
                user.failed_login_count = 0
        add_audit(
            session,
            actor_user_id=user.id if user is not None else None,
            actor_username=user.username if user is not None else username,
            action="login_failed",
            ip_address=client_ip,
            user_agent=user_agent,
        )
        await session.commit()
        raise HTTPException(status_code=401, detail="用户名或密码错误")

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
