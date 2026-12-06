from __future__ import annotations

import pytest
from sqlalchemy import func, select

from app.db.models import (
    Device,
    DeviceSettings,
    DrinkEvent,
    PostureRecord,
    WaterReading,
)
from app.mqtt.handlers import MessageHandler
from tests.conftest import FakeDispatcher, device_online, message_handler, send_mqtt


class FakePublisher:
    def __init__(self) -> None:
        self.published: list[str] = []

    async def publish(self, device_id: str) -> None:
        self.published.append(device_id)


async def _count(app, model) -> int:
    async with app.state.session_factory() as session:
        return await session.scalar(select(func.count(model.id))) or 0


@pytest.mark.asyncio
async def test_business_events_are_idempotent_and_sampled(app) -> None:
    publisher = FakePublisher()
    handler = MessageHandler(
        app.state.settings,
        app.state.session_factory,
        FakeDispatcher(),
        publisher=publisher,
    )
    await device_online(handler, "sim-base-01", model="bottle-base-c3")

    heartbeat = {
        "v": 1,
        "device_id": "sim-base-01",
        "model": "bottle-base-c3",
        "tds_ppm": 138,
        "water_temp_c": 25.0,
        "turbidity_ntu": 0.8,
    }
    await send_mqtt(handler, "sim-base-01", "heartbeat", heartbeat)
    await send_mqtt(handler, "sim-base-01", "heartbeat", heartbeat)
    assert await _count(app, WaterReading) == 1

    changed = dict(heartbeat, tds_ppm=210)
    await send_mqtt(handler, "sim-base-01", "heartbeat", changed)
    assert await _count(app, WaterReading) == 2

    drink = {
        "v": 1,
        "device_id": "sim-base-01",
        "event_id": "drink-1",
        "kind": "drank",
        "amount_ml": 130,
    }
    await send_mqtt(handler, "sim-base-01", "drink", drink)
    await send_mqtt(handler, "sim-base-01", "drink", drink)
    assert await _count(app, DrinkEvent) == 1

    posture = {
        "v": 1,
        "device_id": "sim-base-01",
        "record_id": "posture-1",
        "kind": "slouch",
        "score": 55,
        "confidence": 0.88,
    }
    await send_mqtt(handler, "sim-base-01", "posture", posture)
    await send_mqtt(handler, "sim-base-01", "posture", posture)
    assert await _count(app, PostureRecord) == 1
    assert "sim-base-01" in publisher.published

    reminder = {
        "v": 1,
        "device_id": "sim-base-01",
        "request_id": "rem-1",
        "scene": "posture",
        "action": "spoken",
    }
    await send_mqtt(handler, "sim-base-01", "reminder", reminder)
    async with app.state.session_factory() as session:
        row = await session.get(DeviceSettings, "sim-base-01")
        assert row is not None
        assert row.last_posture_at is not None

    await send_mqtt(
        handler,
        "sim-base-01",
        "command/result",
        {
            "v": 1,
            "device_id": "sim-base-01",
            "request_id": "cmd-water-1",
            "type": "measure_water",
            "ok": True,
            "data": {"ppm": 168, "water_temp_c": 24.5, "turbidity_ntu": 0.7},
        },
    )
    await send_mqtt(
        handler,
        "sim-base-01",
        "command/result",
        {
            "v": 1,
            "device_id": "sim-base-01",
            "request_id": "cmd-posture-1",
            "type": "posture_check",
            "ok": True,
            "data": {"result": "upright", "score": 92, "confidence": 0.91},
        },
    )
    async with app.state.session_factory() as session:
        device = await session.get(Device, "sim-base-01")
        assert device is not None
        assert device.tds_ppm == 168
        water = (
            await session.execute(
                select(WaterReading).where(
                    WaterReading.measurement_id == "cmd-water-1"
                )
            )
        ).scalars().first()
        assert water is not None and water.ppm == 168
        posture_row = (
            await session.execute(
                select(PostureRecord).where(
                    PostureRecord.record_id == "cmd-posture-1"
                )
            )
        ).scalars().first()
        assert posture_row is not None and posture_row.kind == "upright"


@pytest.mark.asyncio
async def test_unknown_topics_are_ignored(app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await handler.handle(
        "smartbottle/v1/devices/sim-dock-01/unknown",
        b'{"v":1,"device_id":"sim-dock-01"}',
    )
    async with app.state.session_factory() as session:
        assert await session.get(Device, "sim-dock-01") is None
