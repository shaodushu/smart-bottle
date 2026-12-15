from __future__ import annotations

import json
import logging

from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.time import utcnow
from app.db.models import Device
from app.mqtt.dispatcher import OtaDispatcher
from app.mqtt.schemas import (
    CheckPayload,
    CommandResultPayload,
    DrinkPayload,
    HeartbeatPayload,
    HelloPayload,
    PosturePayload,
    ProgressPayload,
    ReminderPayload,
    ResultPayload,
    StatusPayload,
    WaterPayload,
)
from app.mqtt.topics import parse_topic
from app.services.app_service import (
    _clamp_float,
    _clamp_int,
    get_or_create_settings,
    parse_occurred_at,
    record_drink,
    record_posture,
    record_reminder_ack,
    record_water,
    sample_heartbeat_water,
    update_device_water,
)
from app.services.app_state_service import AppStatePublisher
from app.services.command_service import CommandBroker
from app.services.deployment_service import handle_progress, handle_result
from app.services.device_service import (
    get_or_create_device,
    handle_heartbeat,
    handle_hello,
    handle_status,
)

logger = logging.getLogger(__name__)


def _opt_int(value, minimum: int | None = None, maximum: int | None = None) -> int | None:
    return None if value is None else _clamp_int(value, minimum, maximum)


def _opt_float(
    value, minimum: float | None = None, maximum: float | None = None
) -> float | None:
    return None if value is None else _clamp_float(value, minimum, maximum)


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
        *,
        publisher: AppStatePublisher | None = None,
        commands: CommandBroker | None = None,
    ) -> None:
        self.settings = settings
        self.session_factory = session_factory
        self.dispatcher = dispatcher
        self.publisher = publisher
        self.commands = commands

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

        if not self.settings.device_auto_register:
            async with self.session_factory() as probe:
                exists = await probe.scalar(
                    select(Device.id).where(Device.id == device_id)
                )
            if exists is None:
                logger.warning("未预建设备 %s 的消息已丢弃", device_id)
                return

        resolved: tuple[str, str, dict] | None = None
        publish_state = False
        try:
            async with self.session_factory() as session:
                now = utcnow()
                if suffix == "status":
                    payload_model = StatusPayload.model_validate(data)
                    await handle_status(session, device_id, payload_model.model_dump())
                    publish_state = True
                elif suffix == "heartbeat":
                    payload_model = HeartbeatPayload.model_validate(data)
                    device = await handle_heartbeat(
                        session, device_id, payload_model.model_dump()
                    )
                    await sample_heartbeat_water(
                        session,
                        device,
                        now,
                        sample_seconds=self.settings.water_heartbeat_sample_seconds,
                        delta_ppm=self.settings.water_heartbeat_delta_ppm,
                    )
                    publish_state = True
                elif suffix == "hello":
                    payload_model = HelloPayload.model_validate(data)
                    await handle_hello(session, device_id, payload_model.model_dump())
                    publish_state = True
                elif suffix == "drink":
                    payload_model = DrinkPayload.model_validate(data)
                    await _touch(session, device_id, None)
                    await record_drink(
                        session,
                        device_id=device_id,
                        event_id=payload_model.event_id,
                        kind=payload_model.kind,
                        amount_ml=_clamp_int(payload_model.amount_ml, 0, 2000),
                        away_minutes=_clamp_int(payload_model.away_minutes, 0, 1440),
                        occurred_at=parse_occurred_at(payload_model.ts, now),
                        received_at=now,
                    )
                    publish_state = True
                elif suffix == "posture":
                    payload_model = PosturePayload.model_validate(data)
                    await _touch(session, device_id, None)
                    await record_posture(
                        session,
                        device_id=device_id,
                        record_id=payload_model.record_id,
                        kind=payload_model.kind,
                        score=_clamp_int(payload_model.score, 0, 100),
                        confidence=_clamp_float(payload_model.confidence, 0, 1),
                        occurred_at=parse_occurred_at(payload_model.ts, now),
                        received_at=now,
                    )
                    publish_state = True
                elif suffix == "water":
                    payload_model = WaterPayload.model_validate(data)
                    device = await _touch(session, device_id, None)
                    ppm = _clamp_int(payload_model.ppm, 0, 5000)
                    temp = _opt_float(payload_model.water_temp_c, -55, 125)
                    turbidity = _opt_float(payload_model.turbidity_ntu, 0, 3000)
                    await record_water(
                        session,
                        device_id=device_id,
                        ppm=ppm,
                        water_temp_c=temp,
                        turbidity_ntu=turbidity,
                        occurred_at=parse_occurred_at(payload_model.ts, now),
                        received_at=now,
                        measurement_id=payload_model.measurement_id,
                        source="device",
                    )
                    await update_device_water(session, device, ppm, temp, turbidity)
                    publish_state = True
                elif suffix == "reminder":
                    payload_model = ReminderPayload.model_validate(data)
                    await _touch(session, device_id, None)
                    occurred = parse_occurred_at(payload_model.ts, now)
                    await record_reminder_ack(
                        session,
                        device_id=device_id,
                        scene=payload_model.scene,
                        action=payload_model.action,
                        request_id=payload_model.request_id,
                        event_id=payload_model.event_id,
                        voice_id=payload_model.voice_id,
                        reason=payload_model.reason,
                        occurred_at=occurred,
                        received_at=now,
                    )
                    settings_row = await get_or_create_settings(session, device_id, now)
                    if payload_model.scene == "drink":
                        if (
                            settings_row.last_drink_at is None
                            or occurred > settings_row.last_drink_at
                        ):
                            settings_row.last_drink_at = occurred
                    else:
                        if (
                            settings_row.last_posture_at is None
                            or occurred > settings_row.last_posture_at
                        ):
                            settings_row.last_posture_at = occurred
                    publish_state = True
                elif suffix == "command/result":
                    payload_model = CommandResultPayload.model_validate(data)
                    device = await _touch(session, device_id, None)
                    result = {
                        "ok": payload_model.ok,
                        "type": payload_model.type,
                        "request_id": payload_model.request_id,
                        "data": payload_model.data or {},
                        "error": payload_model.error,
                    }
                    body = result["data"]
                    if payload_model.ok and payload_model.type == "measure_water":
                        if "ppm" in body:
                            ppm = _clamp_int(body.get("ppm"), 0, 5000)
                            temp = _opt_float(body.get("water_temp_c"), -55, 125)
                            turbidity = _opt_float(body.get("turbidity_ntu"), 0, 3000)
                            await record_water(
                                session,
                                device_id=device_id,
                                ppm=ppm,
                                water_temp_c=temp,
                                turbidity_ntu=turbidity,
                                occurred_at=parse_occurred_at(payload_model.ts, now),
                                received_at=now,
                                measurement_id=payload_model.request_id,
                                source="measure",
                            )
                            await update_device_water(session, device, ppm, temp, turbidity)
                    elif payload_model.ok and payload_model.type == "posture_check":
                        kind = str(body.get("result") or "")
                        if kind in {"upright", "slouch"}:
                            # 抽查复用最近一轮识别那条记录（record_id 相同 → 幂等不重复）；
                            # 旧固件/旧 bridge 不带 record_id 时退回 request_id。
                            await record_posture(
                                session,
                                device_id=device_id,
                                record_id=str(
                                    body.get("record_id")
                                    or payload_model.request_id
                                ),
                                kind=kind,
                                score=_clamp_int(body.get("score"), 0, 100),
                                confidence=_clamp_float(body.get("confidence"), 0, 1),
                                occurred_at=parse_occurred_at(payload_model.ts, now),
                                received_at=now,
                            )
                    elif payload_model.ok and payload_model.type in {
                        "tare_weight",
                        "calibrate_weight",
                    }:
                        if "weight_g" in body:
                            device.weight_g = _clamp_int(
                                body.get("weight_g"), 0, 5000
                            )
                    resolved = (device_id, payload_model.request_id, result)
                    publish_state = True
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

        if resolved is not None and self.commands is not None:
            self.commands.resolve(*resolved)
        if publish_state and self.publisher is not None:
            await self.publisher.publish(device_id)
        self.dispatcher.wake()
