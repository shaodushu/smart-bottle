from __future__ import annotations

from collections.abc import AsyncIterator
from dataclasses import dataclass
from datetime import timedelta
from urllib.parse import urlparse

from fastapi import Depends, HTTPException, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.security import constant_time_equals, hash_session_token
from app.core.time import utcnow
from app.db.models import AdminSession, AdminUser


@dataclass
class AuthContext:
    user: AdminUser
    session: AdminSession
    settings: Settings


async def get_settings_dep(request: Request) -> Settings:
    return request.app.state.settings


async def require_app_token(
    request: Request,
    settings: Settings = Depends(get_settings_dep),
) -> Settings:
    """Demo app auth: a single shared bearer token, no user accounts."""
    if not settings.app_api_token:
        raise HTTPException(status_code=503, detail="App API 未启用，请先配置 APP_API_TOKEN")
    header = request.headers.get("authorization", "")
    scheme, _, token = header.partition(" ")
    if scheme.lower() != "bearer" or not constant_time_equals(
        token.strip(), settings.app_api_token
    ):
        raise HTTPException(status_code=401, detail="App token 无效")
    return settings


async def get_session(request: Request) -> AsyncIterator[AsyncSession]:
    factory = request.app.state.session_factory
    async with factory() as session:
        yield session


def check_origin(request: Request, settings: Settings) -> None:
    origin = request.headers.get("origin")
    if not origin:
        referer = request.headers.get("referer")
        if referer:
            parsed = urlparse(referer)
            if parsed.scheme and parsed.netloc:
                origin = f"{parsed.scheme}://{parsed.netloc}"
    if origin and origin not in settings.admin_origin_list:
        raise HTTPException(status_code=403, detail="请求来源不被允许")


async def get_auth(
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AuthContext:
    token = request.cookies.get(settings.cookie_name)
    if not token:
        raise HTTPException(status_code=401, detail="未登录或会话已过期")
    token_hash = hash_session_token(token)
    result = await session.execute(
        select(AdminSession, AdminUser)
        .join(AdminUser, AdminSession.user_id == AdminUser.id)
        .where(AdminSession.token_hash == token_hash)
    )
    row = result.first()
    if row is None:
        raise HTTPException(status_code=401, detail="未登录或会话已过期")
    admin_session, user = row
    now = utcnow()
    if (
        admin_session.revoked_at is not None
        or admin_session.expires_at <= now
        or not user.is_active
    ):
        raise HTTPException(status_code=401, detail="未登录或会话已过期")
    if now - admin_session.last_seen_at > timedelta(minutes=1):
        admin_session.last_seen_at = now
        await session.commit()
    return AuthContext(user=user, session=admin_session, settings=settings)


async def require_admin(auth: AuthContext = Depends(get_auth)) -> AuthContext:
    return auth


async def require_csrf(
    request: Request,
    auth: AuthContext = Depends(get_auth),
) -> AuthContext:
    check_origin(request, auth.settings)
    token = request.headers.get("x-csrf-token")
    if not token or not constant_time_equals(token, auth.session.csrf_token):
        raise HTTPException(status_code=403, detail="CSRF 校验失败，请刷新页面后重试")
    return auth
