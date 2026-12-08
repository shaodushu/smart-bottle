from __future__ import annotations

import asyncio
import logging
from datetime import timedelta

from sqlalchemy import delete
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.time import utcnow
from app.db.models import (
    AdminSession,
    AppSession,
    DeviceHeartbeat,
    DrinkEvent,
    EmailCode,
    PostureRecord,
    ReminderEvent,
    WaterReading,
)

logger = logging.getLogger(__name__)


class RetentionWorker:
    def __init__(
        self,
        settings: Settings,
        session_factory: async_sessionmaker[AsyncSession],
    ) -> None:
        self.settings = settings
        self.session_factory = session_factory
        self._stopping = asyncio.Event()

    async def stop(self) -> None:
        self._stopping.set()

    async def run(self) -> None:
        while not self._stopping.is_set():
            try:
                await self.cleanup_once()
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001
                logger.exception("Retention worker failed")
            try:
                await asyncio.wait_for(self._stopping.wait(), timeout=24 * 3600)
            except TimeoutError:
                pass

    async def cleanup_once(self) -> None:
        now = utcnow()
        heartbeat_cutoff = now - timedelta(days=self.settings.heartbeat_retention_days)
        business_cutoff = now - timedelta(days=self.settings.app_data_retention_days)
        session_cutoff = now - timedelta(days=1)
        async with self.session_factory() as session:
            await session.execute(
                delete(DeviceHeartbeat).where(DeviceHeartbeat.received_at < heartbeat_cutoff)
            )
            for model, column in (
                (DrinkEvent, DrinkEvent.received_at),
                (PostureRecord, PostureRecord.received_at),
                (WaterReading, WaterReading.received_at),
                (ReminderEvent, ReminderEvent.received_at),
            ):
                await session.execute(delete(model).where(column < business_cutoff))
            for model in (AdminSession, AppSession):
                await session.execute(
                    delete(model).where(
                        (model.expires_at < now)
                        | (
                            model.revoked_at.is_not(None)
                            & (model.revoked_at < session_cutoff)
                        )
                    )
                )
            await session.execute(delete(EmailCode).where(EmailCode.created_at < session_cutoff))
            await session.commit()
