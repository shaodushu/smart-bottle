from __future__ import annotations

import asyncio
import logging
from uuid import uuid4

from app.core.config import Settings
from app.core.time import utcnow
from app.mqtt.client import MqttService, MqttUnavailable
from app.mqtt.topics import topic_for

logger = logging.getLogger(__name__)


class CommandBroker:
    """Correlates REST-triggered device commands with MQTT results."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.mqtt: MqttService | None = None
        self._pending: dict[tuple[str, str], asyncio.Future[dict]] = {}

    def attach(self, mqtt: MqttService) -> None:
        self.mqtt = mqtt

    async def request(
        self,
        device_id: str,
        command_type: str,
        *,
        timeout: float | None = None,
        params: dict | None = None,
    ) -> dict:
        mqtt = self.mqtt
        if mqtt is None or not mqtt.is_connected:
            raise MqttUnavailable("MQTT 未连接")
        request_id = str(uuid4())
        loop = asyncio.get_running_loop()
        future: asyncio.Future[dict] = loop.create_future()
        key = (device_id, request_id)
        self._pending[key] = future
        message = {
            "v": 1,
            "type": command_type,
            "request_id": request_id,
            "issued_at": utcnow().isoformat(),
        }
        if params:
            message.update(params)
        try:
            await mqtt.publish(
                topic_for(self.settings, device_id, "command"),
                message,
            )
            return await asyncio.wait_for(
                future,
                timeout=timeout or self.settings.app_command_timeout_seconds,
            )
        finally:
            self._pending.pop(key, None)

    def resolve(self, device_id: str, request_id: str, payload: dict) -> bool:
        future = self._pending.get((device_id, request_id))
        if future is None or future.done():
            return False
        future.set_result(payload)
        return True

    @property
    def pending_count(self) -> int:
        return len(self._pending)
