from __future__ import annotations

from collections.abc import AsyncIterator
from dataclasses import dataclass
from datetime import timedelta
from urllib.parse import urlparse

from fastapi import Depends, HTTPException, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.constants import StationStatus
from app.core.security import constant_time_equals, hash_session_token, hash_station_token
from app.core.time import utcnow
from app.db.models import (
    AdminSession,
    AdminUser,
    AppSession,
    AppUser,
    Device,
    Station,
    UserDevice,
)
from app.services.device_service import normalize_device_id


@dataclass
class AuthContext:
    user: AdminUser
    session: AdminSession
    settings: Settings


@dataclass
class AppAuthContext:
    user: AppUser
    session: AppSession
    settings: Settings


async def get_settings_dep(request: Request) -> Settings:
    return request.app.state.settings


def _bearer_token(request: Request) -> str | None:
    header = request.headers.get("authorization", "")
    scheme, _, token = header.partition(" ")
    if scheme.lower() != "bearer":
        return None
    token = token.strip()
    return token or None


async def get_session(request: Request) -> AsyncIterator[AsyncSession]:
    factory = request.app.state.session_factory
    async with factory() as session:
        yield session


async def require_app_user(
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AppAuthContext:
    """Resolve an app user from an opaque bearer token."""
    token = _bearer_token(request)
    if token is None:
        raise HTTPException(status_code=401, detail="未登录或登录已过期")
    token_hash = hash_session_token(token)
    result = await session.execute(
        select(AppSession, AppUser)
        .join(AppUser, AppSession.user_id == AppUser.id)
        .where(AppSession.token_hash == token_hash)
    )
    row = result.first()
    if row is None:
        raise HTTPException(status_code=401, detail="未登录或登录已过期")
    app_session, user = row
    now = utcnow()
    if (
        app_session.revoked_at is not None
        or app_session.expires_at <= now
        or not user.is_active
    ):
        raise HTTPException(status_code=401, detail="未登录或登录已过期")
    if now - app_session.last_seen_at > timedelta(minutes=1):
        app_session.last_seen_at = now
        await session.commit()
    return AppAuthContext(user=user, session=app_session, settings=settings)


async def device_owned_or_404(
    session: AsyncSession,
    user_id: str,
    device_id: str,
) -> tuple[Device, UserDevice]:
    """Resolve a device the user owns; strangers get the same 404 as missing ones."""
    normalized = normalize_device_id(device_id)
    row = (
        await session.execute(
            select(Device, UserDevice)
            .join(UserDevice, UserDevice.device_id == Device.id)
            .where(Device.id == normalized, UserDevice.user_id == user_id)
        )
    ).first()
    if row is None:
        raise HTTPException(status_code=404, detail="设备不存在或未绑定")
    return row[0], row[1]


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


async def require_station(
    request: Request,
    settings: Settings = Depends(get_settings_dep),
    session: AsyncSession = Depends(get_session),
) -> Settings:
    """Authenticate a station via an admin-approved per-station token.

    Legacy shared keys from STATION_API_KEYS are still accepted for existing
    deployments; new stations pair through /api/v1/station/pair/*.
    """
    provided = request.headers.get("x-station-key", "")
    if not provided:
        raise HTTPException(status_code=401, detail="工位凭证无效")
    keys = settings.station_api_key_list
    if any(constant_time_equals(provided, key) for key in keys):
        return settings
    token_hash = hash_station_token(provided)
    station = await session.scalar(
        select(Station).where(Station.token_hash == token_hash)
    )
    if station is None or station.status != StationStatus.ACTIVE.value:
        raise HTTPException(status_code=401, detail="工位凭证无效")
    now = utcnow()
    if station.last_used_at is None or now - station.last_used_at > timedelta(seconds=30):
        station.last_used_at = now
        await session.commit()
    return settings
