from __future__ import annotations

import asyncio
import json
import logging
import random
from collections.abc import Awaitable, Callable

import aiomqtt

from app.core.config import Settings
from app.mqtt.topics import subscription_topics

logger = logging.getLogger(__name__)


class MqttUnavailable(RuntimeError):
    pass


class MqttService:
    def __init__(
        self,
        settings: Settings,
        on_message: Callable[[str, bytes], Awaitable[None]],
    ) -> None:
        self.settings = settings
        self.on_message = on_message
        self.connected = asyncio.Event()
        self._client: aiomqtt.Client | None = None
        self._stopping = asyncio.Event()
        self._publish_lock = asyncio.Lock()

    @property
    def is_connected(self) -> bool:
        return self._client is not None and self.connected.is_set()

    async def run(self) -> None:
        backoff = 1.0
        while not self._stopping.is_set():
            try:
                async with aiomqtt.Client(
                    hostname=self.settings.mqtt_host,
                    port=self.settings.mqtt_port,
                    username=self.settings.mqtt_username or None,
                    password=self.settings.mqtt_password or None,
                    identifier=self.settings.mqtt_client_id,
                    clean_session=False,
                    protocol=aiomqtt.ProtocolVersion.V311,
                ) as client:
                    self._client = client
                    self.connected.set()
                    backoff = 1.0
                    for topic in subscription_topics(self.settings):
                        await client.subscribe(topic, qos=1)
                    logger.info("MQTT connected, subscriptions ready")
                    async for message in client.messages:
                        try:
                            await self.on_message(str(message.topic), message.payload)
                        except Exception:  # noqa: BLE001
                            logger.exception("MQTT message handler failed")
            except asyncio.CancelledError:
                raise
            except Exception as exc:  # noqa: BLE001
                logger.warning("MQTT connection lost: %s", exc)
            finally:
                self._client = None
                self.connected.clear()
            if self._stopping.is_set():
                break
            delay = min(60.0, backoff) + random.uniform(0, 0.5)
            await asyncio.sleep(delay)
            backoff = min(60.0, backoff * 2)

    async def stop(self) -> None:
        self._stopping.set()
        self.connected.clear()

    async def publish(
        self, topic: str, payload: dict | None, *, retain: bool = False
    ) -> None:
        client = self._client
        if client is None or not self.connected.is_set():
            raise MqttUnavailable("MQTT 未连接")
        if payload is None:
            body: str | bytes = b""
        else:
            body = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
        async with self._publish_lock:
            await client.publish(topic, body, qos=1, retain=retain)

    async def clear_retained(self, topic: str) -> None:
        """Delete a retained message by publishing a zero-length payload."""
        await self.publish(topic, None, retain=True)
