from __future__ import annotations

import logging

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.time import utcnow
from app.db.models import UserDevice
from app.mqtt.client import MqttService
from app.mqtt.topics import app_state_topic, app_user_state_topic
from app.services.app_service import build_app_state

logger = logging.getLogger(__name__)


class AppStatePublisher:
    """Publishes the per-user retained state topic after data changes."""

    def __init__(
        self,
        settings: Settings,
        session_factory: async_sessionmaker[AsyncSession],
    ) -> None:
        self.settings = settings
        self.session_factory = session_factory
        self.mqtt: MqttService | None = None

    def attach(self, mqtt: MqttService) -> None:
        self.mqtt = mqtt

    async def _owner(self, device_id: str) -> str | None:
        async with self.session_factory() as session:
            return await session.scalar(
                select(UserDevice.user_id).where(UserDevice.device_id == device_id)
            )

    async def publish(self, device_id: str) -> None:
        mqtt = self.mqtt
        if mqtt is None or not mqtt.is_connected:
            return
        try:
            user_id = await self._owner(device_id)
            if user_id is None:
                # Nobody can see it any more: never leave stale retained state.
                await self.clear(device_id)
                return
            async with self.session_factory() as session:
                bound_at = await session.scalar(
                    select(UserDevice.bound_at).where(UserDevice.device_id == device_id)
                )
                state = await build_app_state(
                    session,
                    device_id,
                    offset_minutes=self.settings.app_timezone_offset_minutes,
                    posture_interval_minutes=self.settings.posture_interval_minutes,
                    drink_cap=self.settings.drink_daily_cap,
                    posture_cap=self.settings.posture_daily_cap,
                    now=utcnow(),
                    history_since=bound_at,
                )
            await mqtt.publish(
                app_user_state_topic(self.settings, user_id, device_id),
                state.model_dump(mode="json"),
                retain=True,
            )
        except Exception:  # noqa: BLE001
            logger.exception("Failed to publish app state for %s", device_id)

    async def clear(self, device_id: str, user_id: str | None = None) -> None:
        """Drop retained state for one device (all owners if unknown)."""
        mqtt = self.mqtt
        if mqtt is None or not mqtt.is_connected:
            return
        try:
            if user_id is None:
                user_id = await self._owner(device_id)
            topics = [app_state_topic(self.settings, device_id)]
            if user_id is not None:
                topics.append(app_user_state_topic(self.settings, user_id, device_id))
            async with self.session_factory() as session:
                # Devices may have been bound to previous users as well.
                history = await session.execute(
                    select(UserDevice.user_id).where(UserDevice.device_id == device_id)
                )
                for owner in history.scalars():
                    topic = app_user_state_topic(self.settings, owner, device_id)
                    if topic not in topics:
                        topics.append(topic)
            for topic in topics:
                try:
                    await mqtt.clear_retained(topic)
                except Exception:  # noqa: BLE001
                    logger.warning("Failed to clear retained topic %s", topic)
        except Exception:  # noqa: BLE001
            logger.exception("Failed to clear app state for %s", device_id)
