from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.db.models import AdminUser
from app.services.auth_service import EMAIL_RE


def normalize_admin_email(raw: str) -> str:
    email = str(raw or "").strip().lower()
    if not email or len(email) > 254 or not EMAIL_RE.fullmatch(email):
        raise RuntimeError("ADMIN_EMAIL 必须是有效的邮箱地址")
    return email


def configured_admin_email(settings: Settings) -> str:
    """Resolve the admin login mailbox: ADMIN_EMAIL, else SMTP_FROM/SMTP_USERNAME."""
    raw = settings.admin_email or settings.smtp_from or settings.smtp_username
    return normalize_admin_email(raw)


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
