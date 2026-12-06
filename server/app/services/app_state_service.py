from __future__ import annotations

import logging

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.time import utcnow
from app.mqtt.client import MqttService
from app.mqtt.topics import app_state_topic
from app.services.app_service import build_app_state

logger = logging.getLogger(__name__)


class AppStatePublisher:
    """Publishes the app-facing retained state topic after data changes."""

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

    async def publish(self, device_id: str) -> None:
        mqtt = self.mqtt
        if mqtt is None or not mqtt.is_connected:
            return
        try:
            async with self.session_factory() as session:
                state = await build_app_state(
                    session,
                    device_id,
                    offset_minutes=self.settings.app_timezone_offset_minutes,
                    posture_interval_minutes=self.settings.posture_interval_minutes,
                    drink_cap=self.settings.drink_daily_cap,
                    posture_cap=self.settings.posture_daily_cap,
                    now=utcnow(),
                )
            await mqtt.publish(
                app_state_topic(self.settings, device_id),
                state.model_dump(mode="json"),
                retain=True,
            )
        except Exception:  # noqa: BLE001
            logger.exception("Failed to publish app state for %s", device_id)
