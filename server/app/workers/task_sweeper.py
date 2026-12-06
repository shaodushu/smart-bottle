from __future__ import annotations

import asyncio
import logging

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.services.deployment_service import mark_tasks_timed_out

logger = logging.getLogger(__name__)


class TaskSweeper:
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
                async with self.session_factory() as session:
                    changed = await mark_tasks_timed_out(session, self.settings)
                    if changed:
                        await session.commit()
                        logger.info("Marked %s upgrade task(s) timed out", changed)
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001
                logger.exception("Task sweeper failed")
            try:
                await asyncio.wait_for(self._stopping.wait(), timeout=15.0)
            except TimeoutError:
                pass
