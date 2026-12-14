from __future__ import annotations

import logging

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AppAuthContext, get_session, get_settings_dep, require_app_user
from app.core.config import Settings
from app.core.time import utcnow
from app.schemas.auth_app import (
    AuthOut,
    EmailCodeIn,
    EmailCodeOut,
    LoginIn,
)
from app.services import auth_service
from app.services.email_service import send_code_email

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/v1/app/auth", tags=["app-auth"])


def _client_ip(request: Request) -> str | None:
    return request.client.host if request.client else None


async def _auth_out(
    session: AsyncSession,
    settings: Settings,
    user,
    app_session,
    token: str,
    *,
    is_new_user: bool = False,
) -> AuthOut:
    await auth_service.sync_mqtt_user(settings, user)
    return AuthOut(
        token=token,
        expires_at=app_session.expires_at,
        user=user,
        mqtt=auth_service.mqtt_credentials(settings, user),
        is_new_user=is_new_user,
    )


@router.post("/email-code", response_model=EmailCodeOut)
async def request_email_code(
    payload: EmailCodeIn,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> EmailCodeOut:
    """Send a login code. Unknown emails are fine: login auto-registers."""
    email = auth_service.normalize_email(payload.email)
    code = await auth_service.issue_email_code(
        session, settings, email, "login", _client_ip(request)
    )
    await send_code_email(settings, email, code, "login")
    return EmailCodeOut(expires_in_seconds=settings.email_code_ttl_seconds)


@router.post("/login", response_model=AuthOut)
async def login(
    payload: LoginIn,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AuthOut:
    """验证码登录。账号不存在时自动注册并分配随机昵称/头像。"""
    email = auth_service.normalize_email(payload.email)
    ok = await auth_service.verify_email_code(
        session, settings, email, "login", payload.code
    )
    if not ok:
        await session.commit()
        raise HTTPException(status_code=422, detail="验证码无效或已过期")

    user = await auth_service.find_user_by_email(session, email)
    is_new_user = user is None
    if user is None:
        user = await auth_service.create_user(session, email)
    if not user.is_active:
        await session.commit()
        raise HTTPException(status_code=403, detail="账号已被禁用，请联系管理员")

    user.last_login_at = utcnow()
    user.failed_login_count = 0
    user.locked_until = None
    app_session, token = await auth_service.create_session(
        session,
        settings,
        user,
        _client_ip(request),
        request.headers.get("user-agent"),
    )
    await session.commit()
    return await _auth_out(
        session, settings, user, app_session, token, is_new_user=is_new_user
    )


@router.post("/logout", status_code=204)
async def logout(
    auth: AppAuthContext = Depends(require_app_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    auth.session.revoked_at = utcnow()
    await session.commit()
    return Response(status_code=204)


@router.get("/me", response_model=AuthOut)
async def me(auth: AppAuthContext = Depends(require_app_user)) -> AuthOut:
    return AuthOut(
        token="",
        expires_at=auth.session.expires_at,
        user=auth.user,
        mqtt=auth_service.mqtt_credentials(auth.settings, auth.user),
    )
