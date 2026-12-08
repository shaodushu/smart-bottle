from __future__ import annotations

import asyncio
import logging
import re
from datetime import timedelta
from uuid import uuid4

from fastapi import HTTPException
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.security import (
    derive_mqtt_password,
    generate_email_code,
    generate_session_token,
    hash_email_code,
    hash_password,
    hash_session_token,
    verify_password,
)
from app.core.time import utcnow
from app.db.models import AppSession, AppUser, EmailCode
from app.mqtt.topics import app_user_topic_prefix
from app.schemas.auth_app import MqttCredentialsOut
from app.services.mqtt_admin import DynsecAdmin, DynsecUnavailable

logger = logging.getLogger(__name__)

EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def normalize_email(raw: str) -> str:
    value = str(raw or "").strip().lower()
    if len(value) > 254 or not EMAIL_RE.fullmatch(value):
        raise HTTPException(status_code=422, detail="邮箱格式不正确")
    return value


async def find_user_by_email(session: AsyncSession, email: str) -> AppUser | None:
    return await session.scalar(select(AppUser).where(AppUser.email == email))


# --------------------------------------------------------------- email codes


async def issue_email_code(
    session: AsyncSession,
    settings: Settings,
    email: str,
    purpose: str,
    requested_ip: str | None = None,
) -> str:
    """Create a verification code, applying cooldown and hourly limits."""
    now = utcnow()
    recent = await session.scalar(
        select(func.max(EmailCode.created_at)).where(
            EmailCode.email == email,
            EmailCode.purpose == purpose,
        )
    )
    if recent is not None:
        elapsed = (now - recent).total_seconds()
        if elapsed < settings.email_code_cooldown_seconds:
            raise HTTPException(status_code=429, detail="验证码发送太频繁，请稍后再试")
    hour_ago = now - timedelta(hours=1)
    sent_last_hour = await session.scalar(
        select(func.count(EmailCode.id)).where(
            EmailCode.email == email,
            EmailCode.purpose == purpose,
            EmailCode.created_at >= hour_ago,
        )
    )
    if (sent_last_hour or 0) >= settings.email_code_hourly_limit:
        raise HTTPException(status_code=429, detail="本小时验证码次数已用完，请稍后再试")

    code = generate_email_code()
    session.add(
        EmailCode(
            email=email,
            purpose=purpose,
            code_hash=hash_email_code(code, settings.credential_secret),
            expires_at=now + timedelta(seconds=settings.email_code_ttl_seconds),
            requested_ip=requested_ip,
            created_at=now,
        )
    )
    await session.commit()
    return code


async def verify_email_code(
    session: AsyncSession,
    settings: Settings,
    email: str,
    purpose: str,
    code: str,
) -> bool:
    """Consume a matching code; wrong attempts count against the row."""
    now = utcnow()
    row = (
        await session.execute(
            select(EmailCode)
            .where(
                EmailCode.email == email,
                EmailCode.purpose == purpose,
                EmailCode.consumed_at.is_(None),
                EmailCode.expires_at > now,
            )
            .order_by(EmailCode.created_at.desc())
            .limit(1)
        )
    ).scalars().first()
    if row is None:
        return False
    if row.attempts >= settings.email_code_max_attempts:
        return False
    row.attempts += 1
    expected = hash_email_code("".join(code.split()), settings.credential_secret)
    if expected != row.code_hash:
        await session.commit()
        return False
    row.consumed_at = now
    return True


# ------------------------------------------------------------------- accounts


async def create_user(
    session: AsyncSession,
    email: str,
    password: str,
    display_name: str = "",
) -> AppUser:
    now = utcnow()
    user = AppUser(
        id=str(uuid4()),
        email=email,
        password_hash=await asyncio.to_thread(hash_password, password),
        display_name=display_name.strip()[:64],
        created_at=now,
        updated_at=now,
    )
    session.add(user)
    await session.flush()
    return user


async def set_password(session: AsyncSession, user: AppUser, new_password: str) -> None:
    user.password_hash = await asyncio.to_thread(hash_password, new_password)
    user.updated_at = utcnow()
    await session.flush()


async def authenticate(
    session: AsyncSession,
    settings: Settings,
    email: str,
    password: str,
) -> AppUser:
    user = await find_user_by_email(session, email)
    now = utcnow()
    if user is not None and user.locked_until is not None and user.locked_until > now:
        raise HTTPException(status_code=429, detail="登录失败次数过多，请稍后再试")
    if user is None or not await asyncio.to_thread(
        verify_password, password, user.password_hash
    ):
        if user is not None:
            user.failed_login_count += 1
            if user.failed_login_count >= settings.login_max_failures:
                user.locked_until = now + timedelta(minutes=settings.login_lock_minutes)
                user.failed_login_count = 0
            await session.commit()
        raise HTTPException(status_code=401, detail="邮箱或密码错误")
    if not user.is_active:
        raise HTTPException(status_code=403, detail="账号已被禁用，请联系管理员")
    user.failed_login_count = 0
    user.locked_until = None
    user.last_login_at = now
    return user


async def create_session(
    session: AsyncSession,
    settings: Settings,
    user: AppUser,
    ip_address: str | None = None,
    user_agent: str | None = None,
) -> tuple[AppSession, str]:
    token = generate_session_token()
    now = utcnow()
    app_session = AppSession(
        id=str(uuid4()),
        user_id=user.id,
        token_hash=hash_session_token(token),
        created_at=now,
        last_seen_at=now,
        expires_at=now + timedelta(days=settings.app_session_ttl_days),
        ip_address=ip_address,
        user_agent=(user_agent or "")[:256] or None,
    )
    session.add(app_session)
    await session.flush()
    return app_session, token


async def revoke_other_sessions(
    session: AsyncSession, user_id: str, keep_session_id: str
) -> None:
    rows = (
        await session.execute(
            select(AppSession).where(
                AppSession.user_id == user_id,
                AppSession.id != keep_session_id,
                AppSession.revoked_at.is_(None),
            )
        )
    ).scalars()
    now = utcnow()
    for row in rows:
        row.revoked_at = now


async def revoke_all_sessions(session: AsyncSession, user_id: str) -> None:
    rows = (
        await session.execute(
            select(AppSession).where(
                AppSession.user_id == user_id, AppSession.revoked_at.is_(None)
            )
        )
    ).scalars()
    now = utcnow()
    for row in rows:
        row.revoked_at = now


# ------------------------------------------------------------------ MQTT creds


def mqtt_credentials(settings: Settings, user: AppUser) -> MqttCredentialsOut | None:
    if not settings.mqtt_enabled:
        return None
    return MqttCredentialsOut(
        url=settings.mqtt_ws_public_url,
        username=user.id,
        password=derive_mqtt_password(
            settings.credential_secret, user.id, user.mqtt_epoch
        ),
        topic_prefix=app_user_topic_prefix(settings, user.id),
    )


async def sync_mqtt_user(settings: Settings, user: AppUser, *, disabled: bool = False) -> None:
    """Best-effort dynsec update; never blocks account operations."""
    admin = DynsecAdmin(settings)
    if not admin.enabled:
        return
    creds = mqtt_credentials(settings, user)
    if creds is None:
        return
    try:
        if disabled:
            await admin.disable(user.id)
        else:
            await admin.ensure_user(user.id, creds.password)
    except DynsecUnavailable as exc:
        logger.warning("dynsec 同步失败 user=%s: %s", user.id, exc)
