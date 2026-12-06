from __future__ import annotations

import asyncio
import logging

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.services.app_state_service import AppStatePublisher
from app.services.device_service import (
    mark_stale_devices_offline,
    stale_device_ids,
)

logger = logging.getLogger(__name__)


class OnlineSweeper:
    def __init__(
        self,
        settings: Settings,
        session_factory: async_sessionmaker[AsyncSession],
        publisher: AppStatePublisher | None = None,
    ) -> None:
        self.settings = settings
        self.session_factory = session_factory
        self.publisher = publisher
        self._stopping = asyncio.Event()

    async def stop(self) -> None:
        self._stopping.set()

    async def run(self) -> None:
        while not self._stopping.is_set():
            try:
                async with self.session_factory() as session:
                    stale_ids = await stale_device_ids(session, self.settings)
                    changed = await mark_stale_devices_offline(session, self.settings)
                    if changed:
                        await session.commit()
                        logger.info("Marked %s device(s) offline by staleness", changed)
                        if self.publisher is not None:
                            for device_id in stale_ids:
                                await self.publisher.publish(device_id)
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001
                logger.exception("Online sweeper failed")
            try:
                await asyncio.wait_for(self._stopping.wait(), timeout=15.0)
            except TimeoutError:
                pass
