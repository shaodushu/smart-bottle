from __future__ import annotations

import re

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.db.models import AdminUser
from app.services.auth_service import EMAIL_RE


def normalize_admin_email(raw: str) -> str:
    email = str(raw or "").strip().lower()
    if not email or len(email) > 254 or not EMAIL_RE.fullmatch(email):
        raise RuntimeError("管理员邮箱必须是有效的邮箱地址")
    return email


def configured_admin_email(settings: Settings) -> str:
    """Resolve the primary admin login mailbox: ADMIN_EMAIL, else SMTP_FROM/USERNAME."""
    raw = settings.admin_email or settings.smtp_from or settings.smtp_username
    return normalize_admin_email(raw)


def parse_admin_emails(raw: str) -> list[str]:
    """Parse comma-separated additional admin emails (deduped, lowercased)."""
    emails: list[str] = []
    for item in str(raw or "").split(","):
        value = item.strip()
        if not value:
            continue
        try:
            email = normalize_admin_email(value)
        except RuntimeError as exc:
            raise RuntimeError(f"ADMIN_EMAILS 包含无效邮箱：{value}") from exc
        if email not in emails:
            emails.append(email)
    return emails


def _admin_username_base(email: str) -> str:
    local = email.split("@", 1)[0]
    cleaned = re.sub(r"[^a-z0-9._-]+", "", local.lower())
    return (cleaned or "admin")[:48]


async def _unique_admin_username(session: AsyncSession, email: str) -> str:
    base = _admin_username_base(email)
    candidate = base
    suffix = 2
    while (
        await session.scalar(select(AdminUser.id).where(AdminUser.username == candidate))
        is not None
    ):
        candidate = f"{base}-{suffix}"[:64]
        suffix += 1
    return candidate


async def seed_admin(session: AsyncSession, settings: Settings) -> AdminUser:
    existing = await session.scalar(select(AdminUser).order_by(AdminUser.id).limit(1))
    if existing is not None:
        if not existing.email:
            if not (settings.admin_email or settings.smtp_from or settings.smtp_username):
                raise RuntimeError("现有管理员账号缺少登录邮箱，请在 .env 设置 ADMIN_EMAIL 后重启")
            existing.email = configured_admin_email(settings)
            await session.commit()
            await session.refresh(existing)
        return existing
    email = configured_admin_email(settings)
    user = AdminUser(
        username=settings.admin_username,
        email=email,
        password_hash="",
        display_name=settings.admin_display_name,
        is_active=True,
    )
    session.add(user)
    await session.commit()
    await session.refresh(user)
    return user


async def ensure_admin_by_email(
    session: AsyncSession,
    email: str,
    *,
    display_name: str | None = None,
) -> tuple[AdminUser, bool]:
    """Create or reactivate an admin row for an already-normalized email.

    Returns (user, changed). Existing active admins are left untouched.
    """
    existing = await session.scalar(
        select(AdminUser).where(AdminUser.email == email).order_by(AdminUser.id).limit(1)
    )
    if existing is not None:
        changed = False
        if not existing.is_active:
            existing.is_active = True
            changed = True
        if existing.failed_login_count or existing.locked_until is not None:
            existing.failed_login_count = 0
            existing.locked_until = None
            changed = True
        if display_name and existing.display_name != display_name:
            existing.display_name = display_name
            changed = True
        if changed:
            await session.commit()
            await session.refresh(existing)
        return existing, changed

    username = await _unique_admin_username(session, email)
    user = AdminUser(
        username=username,
        email=email,
        password_hash="",
        display_name=display_name or username,
        is_active=True,
    )
    session.add(user)
    await session.commit()
    await session.refresh(user)
    return user, True


async def seed_admins(session: AsyncSession, settings: Settings) -> AdminUser:
    """Ensure the primary admin and every ADMIN_EMAILS entry exist (idempotent).

    Startup seeding never re-enables or unlocks an existing admin row; use the
    ``add-admin`` CLI command for that.
    """
    primary = await seed_admin(session, settings)
    for email in parse_admin_emails(settings.admin_emails):
        existing = await session.scalar(
            select(AdminUser.id).where(AdminUser.email == email).limit(1)
        )
        if existing is not None:
            continue
        await ensure_admin_by_email(session, email)
    return primary
