from __future__ import annotations

import logging

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.security import generate_bind_code
from app.core.time import utcnow
from app.db.models import Device, DeviceSettings, UserDevice, VoiceClip, VoiceSelection

logger = logging.getLogger(__name__)


def new_bind_code() -> str:
    return generate_bind_code()


async def ensure_device_bind_codes(
    session_factory: async_sessionmaker[AsyncSession],
) -> int:
    """Give every pre-existing device a bind code (idempotent startup step)."""
    changed = 0
    async with session_factory() as session:
        rows = (
            await session.execute(select(Device).where(Device.bind_code.is_(None)))
        ).scalars()
        now = utcnow()
        for device in rows:
            device.bind_code = new_bind_code()
            device.bind_code_set_at = now
            changed += 1
        if changed:
            await session.commit()
    if changed:
        logger.info("已为 %s 台设备生成绑定码", changed)
    return changed


async def rotate_bind_code(session: AsyncSession, device: Device) -> str:
    device.bind_code = new_bind_code()
    device.bind_code_set_at = utcnow()
    await session.flush()
    return device.bind_code


async def clear_device_business_data(session: AsyncSession, device_id: str) -> None:
    """Drop per-device app data so a new owner starts clean."""
    await session.execute(
        VoiceSelection.__table__.delete().where(VoiceSelection.device_id == device_id)
    )
    await session.execute(
        VoiceClip.__table__.delete().where(VoiceClip.device_id == device_id)
    )
    await session.execute(
        DeviceSettings.__table__.delete().where(DeviceSettings.device_id == device_id)
    )


async def owner_id_for(session: AsyncSession, device_id: str) -> str | None:
    return await session.scalar(
        select(UserDevice.user_id).where(UserDevice.device_id == device_id)
    )


async def all_device_ids(session: AsyncSession) -> list[str]:
    return list((await session.execute(select(Device.id))).scalars())


__all__ = [
    "all_device_ids",
    "clear_device_business_data",
    "ensure_device_bind_codes",
    "new_bind_code",
    "owner_id_for",
    "rotate_bind_code",
]
