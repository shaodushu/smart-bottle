from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.security import hash_password
from app.db.models import AdminUser


async def seed_admin(session: AsyncSession, settings: Settings) -> AdminUser:
    existing = await session.scalar(select(AdminUser).limit(1))
    if existing is not None:
        return existing
    if settings.admin_password.startswith("CHANGE_ME"):
        raise RuntimeError("ADMIN_PASSWORD 仍是示例占位符，请改成强密码")
    if len(settings.admin_password) < 12:
        raise RuntimeError("ADMIN_PASSWORD 必须至少 12 位")
    user = AdminUser(
        username=settings.admin_username,
        password_hash=hash_password(settings.admin_password),
        display_name=settings.admin_display_name,
        is_active=True,
    )
    session.add(user)
    await session.commit()
    await session.refresh(user)
    return user
