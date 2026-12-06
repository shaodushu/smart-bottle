from __future__ import annotations

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import select

from app.db.models import DeviceSettings, ReminderEvent
from app.schemas.app import AppSettingsIn
from app.services.app_service import get_or_create_settings
from app.workers.reminder_scheduler import ReminderScheduler, evaluate_reminder_gate
from tests.conftest import FakeDispatcher, device_online, message_handler


class FakeMqtt:
    def __init__(self) -> None:
        self.is_connected = True
        self.published: list[tuple[str, dict, bool]] = []

    async def publish(self, topic: str, payload: dict, *, retain: bool = False) -> None:
        self.published.append((topic, payload, retain))


class FakePublisher:
    def __init__(self) -> None:
        self.published: list[str] = []

    async def publish(self, device_id: str) -> None:
        self.published.append(device_id)


def _gate(now_minute: int = 12 * 60, count: int = 0):
    return evaluate_reminder_gate(
        scene_enabled=True,
        muted=False,
        now_minute=now_minute,
        windows=[AppSettingsIn().drink_windows[0]],
        dnd_range=None,
        today_count=count,
        daily_cap=8,
        last_at=None,
        now=datetime(2026, 12, 6, tzinfo=UTC),
        cooldown=timedelta(minutes=30),
    )


def test_reminder_gate_rules() -> None:
    assert _gate() == "allowed"
    assert _gate(now_minute=8 * 60) == "outside_window"
    assert _gate(count=8) == "daily_cap"
    assert (
        evaluate_reminder_gate(
            scene_enabled=False,
            muted=False,
            now_minute=12 * 60,
            windows=[AppSettingsIn().drink_windows[0]],
            dnd_range=None,
            today_count=0,
            daily_cap=8,
            last_at=None,
            now=datetime(2026, 12, 6, tzinfo=UTC),
            cooldown=timedelta(minutes=30),
        )
        == "scene_off"
    )


@pytest.mark.asyncio
async def test_scheduler_prefers_posture_and_consumes_drink(app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    now = datetime(2026, 12, 6, 10, 0, tzinfo=UTC)  # 18:00 local (+08)
    async with app.state.session_factory() as session:
        row = await get_or_create_settings(session, "sim-dock-01", now)
        row.settings = AppSettingsIn(demo_mode=True).model_dump()
        row.last_drink_at = now - timedelta(minutes=10)
        row.last_posture_at = now - timedelta(minutes=10)
        await session.commit()

    mqtt = FakeMqtt()
    publisher = FakePublisher()
    scheduler = ReminderScheduler(app.state.settings, app.state.session_factory, publisher)
    scheduler.attach(mqtt)
    changed = await scheduler.tick(now=now)
    assert changed == 1
    assert len(mqtt.published) == 1
    topic, payload, _retain = mqtt.published[0]
    assert topic.endswith("/reminder/command")
    assert payload["scene"] == "posture"
    assert payload["request_id"]
    assert publisher.published == ["sim-dock-01"]

    async with app.state.session_factory() as session:
        row = await session.get(DeviceSettings, "sim-dock-01")
        assert row is not None
        assert row.last_posture_at == now
        assert row.last_drink_at == now
        event = (
            await session.execute(
                select(ReminderEvent).where(
                    ReminderEvent.request_id == payload["request_id"]
                )
            )
        ).scalars().first()
        assert event is not None and event.action == "sent"

    # Demo cooldown is 15s: an immediate second tick must not speak again.
    assert await scheduler.tick(now=now + timedelta(seconds=5)) == 0


@pytest.mark.asyncio
async def test_scheduler_respects_mute(app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    now = datetime(2026, 12, 6, 10, 0, tzinfo=UTC)
    async with app.state.session_factory() as session:
        row = await get_or_create_settings(session, "sim-dock-01", now)
        row.settings = AppSettingsIn(demo_mode=True, muted=True).model_dump()
        row.last_drink_at = now - timedelta(hours=1)
        row.last_posture_at = now - timedelta(hours=1)
        await session.commit()

    mqtt = FakeMqtt()
    scheduler = ReminderScheduler(
        app.state.settings, app.state.session_factory, FakePublisher()
    )
    scheduler.attach(mqtt)
    assert await scheduler.tick(now=now) == 0
    assert mqtt.published == []
