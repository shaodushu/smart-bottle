from __future__ import annotations

from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import DeviceEvent


async def add_device_event(
    session: AsyncSession,
    device_id: str,
    event_type: str,
    message: str | None = None,
    meta: dict | None = None,
) -> DeviceEvent:
    event = DeviceEvent(
        device_id=device_id,
        type=event_type,
        message=message,
        meta=meta,
    )
    session.add(event)
    return event
