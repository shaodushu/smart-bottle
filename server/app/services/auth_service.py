from __future__ import annotations

import logging
import re
import secrets
from datetime import timedelta
from uuid import uuid4

from fastapi import HTTPException
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.security import (
    derive_mqtt_password,
    generate_email_code,
    generate_session_token,
    hash_email_code,
    hash_session_token,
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
            code_plain=code,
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

_ADJECTIVES = (
    "爱喝水的",
    "安静的",
    "元气满满的",
    "慢悠悠的",
    "好奇的",
    "晒太阳的",
    "清爽的",
    "小小的",
    "咕嘟咕嘟的",
)
_NOUNS = (
    "小水獭",
    "柠檬",
    "水母",
    "企鹅",
    "蓝鲸",
    "海豹",
    "河马",
    "青蛙",
    "小鹿",
    "海豚",
)
_AVATARS = ("🐳", "🐧", "🦦", "🐰", "🐼", "🦊", "🐨", "🐸", "🐯", "🦁", "🐬", "🐻")


def random_display_name() -> str:
    return f"{secrets.choice(_ADJECTIVES)}{secrets.choice(_NOUNS)}"


def random_avatar() -> str:
    return secrets.choice(_AVATARS)


async def create_user(session: AsyncSession, email: str) -> AppUser:
    """Code-only account: a random nickname and avatar are assigned here."""
    now = utcnow()
    user = AppUser(
        id=str(uuid4()),
        email=email,
        password_hash="",
        display_name=random_display_name(),
        avatar=random_avatar(),
        created_at=now,
        updated_at=now,
    )
    session.add(user)
    await session.flush()
    return user


async def backfill_profiles(session: AsyncSession) -> int:
    """给免密登录改造前的历史账号补随机昵称/头像。"""
    rows = (
        await session.execute(
            select(AppUser).where(
                or_(
                    AppUser.display_name == "",
                    AppUser.avatar.is_(None),
                    AppUser.avatar == "",
                )
            )
        )
    ).scalars()
    changed = 0
    for user in rows:
        if not (user.display_name or "").strip():
            user.display_name = random_display_name()
        if not user.avatar:
            user.avatar = random_avatar()
        user.updated_at = utcnow()
        changed += 1
    if changed:
        await session.commit()
    return changed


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
