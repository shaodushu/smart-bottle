from __future__ import annotations

import json
import logging

from pydantic import ValidationError
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.time import utcnow
from app.db.models import Device
from app.mqtt.dispatcher import OtaDispatcher
from app.mqtt.schemas import (
    CheckPayload,
    HeartbeatPayload,
    HelloPayload,
    ProgressPayload,
    ResultPayload,
    StatusPayload,
)
from app.mqtt.topics import parse_topic
from app.services.deployment_service import handle_progress, handle_result
from app.services.device_service import (
    get_or_create_device,
    handle_heartbeat,
    handle_hello,
    handle_status,
)

logger = logging.getLogger(__name__)


async def _touch(session: AsyncSession, device_id: str, model: str | None) -> Device:
    device, _created = await get_or_create_device(session, device_id, model)
    now = utcnow()
    device.last_seen_at = now
    device.online = True
    device.offline_reason = None
    device.updated_at = now
    return device


class MessageHandler:
    def __init__(
        self,
        settings: Settings,
        session_factory: async_sessionmaker[AsyncSession],
        dispatcher: OtaDispatcher,
    ) -> None:
        self.settings = settings
        self.session_factory = session_factory
        self.dispatcher = dispatcher

    async def __call__(self, topic: str, payload: bytes) -> None:
        await self.handle(topic, payload)

    async def handle(self, topic: str, payload: bytes) -> None:
        parsed = parse_topic(self.settings, topic)
        if parsed is None:
            logger.debug("Ignoring unknown topic %s", topic)
            return
        device_id, suffix = parsed
        try:
            data = json.loads(payload.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            logger.warning("Malformed MQTT payload on %s", topic)
            return
        if not isinstance(data, dict):
            return
        claimed_id = data.get("device_id")
        if claimed_id and str(claimed_id).strip().lower() != device_id:
            logger.warning("device_id/topic mismatch on %s", topic)
            return

        try:
            async with self.session_factory() as session:
                if suffix == "status":
                    payload_model = StatusPayload.model_validate(data)
                    await handle_status(session, device_id, payload_model.model_dump())
                elif suffix == "heartbeat":
                    payload_model = HeartbeatPayload.model_validate(data)
                    await handle_heartbeat(session, device_id, payload_model.model_dump())
                elif suffix == "hello":
                    payload_model = HelloPayload.model_validate(data)
                    await handle_hello(session, device_id, payload_model.model_dump())
                elif suffix == "ota/check":
                    payload_model = CheckPayload.model_validate(data)
                    await _touch(session, device_id, None)
                    _ = payload_model
                elif suffix == "ota/progress":
                    payload_model = ProgressPayload.model_validate(data)
                    await _touch(session, device_id, None)
                    await handle_progress(session, device_id, payload_model.model_dump())
                elif suffix == "ota/result":
                    payload_model = ResultPayload.model_validate(data)
                    await _touch(session, device_id, None)
                    await handle_result(session, device_id, payload_model.model_dump())
                else:
                    return
                await session.commit()
        except ValidationError as exc:
            logger.warning("Invalid %s payload from %s: %s", suffix, device_id, exc)
            return
        except Exception:  # noqa: BLE001
            logger.exception("Failed to process %s from %s", suffix, device_id)
            return

        self.dispatcher.wake()
