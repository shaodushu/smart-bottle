from __future__ import annotations

import pytest

from app.core.time import utcnow
from app.db.models import UserDevice
from app.services.app_state_service import AppStatePublisher
from tests.conftest import (
    FakeDispatcher,
    FakeMqtt,
    create_app_user,
    device_online,
    message_handler,
)


@pytest.mark.asyncio
async def test_publisher_only_writes_owner_topic(app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")

    mqtt = FakeMqtt()
    publisher = AppStatePublisher(app.state.settings, app.state.session_factory)
    publisher.attach(mqtt)

    # No owner yet: publishing must not leak a retained state for anybody.
    await publisher.publish("sim-dock-01")
    assert all(payload is None for _, payload, _ in mqtt.published)
    assert mqtt.published  # legacy topic was cleared

    user, _token = await create_app_user(app, device_id="sim-dock-01")
    async with app.state.session_factory() as session:
        binding = await session.get(UserDevice, (user.id, "sim-dock-01"))
        assert binding is not None
        binding.bound_at = utcnow()
        await session.commit()

    mqtt.published.clear()
    await publisher.publish("sim-dock-01")

    assert len(mqtt.published) == 1
    topic, payload, retain = mqtt.published[0]
    assert topic == f"smartbottle/v1/app/u/{user.id}/sim-dock-01/state"
    assert retain is True
    assert isinstance(payload, dict)
    assert payload["device"]["id"] == "sim-dock-01"


@pytest.mark.asyncio
async def test_publisher_does_not_leak_previous_owner_history(app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")

    old_user, _ = await create_app_user(
        app, email="old@test.dev", device_id="sim-dock-01"
    )
    # Old owner has a drink event recorded before the handover.
    await message_handler(app, FakeDispatcher()).handle(
        "smartbottle/v1/devices/sim-dock-01/drink",
        b'{"v":1,"device_id":"sim-dock-01","event_id":"evt-1","kind":"drank",'
        b'"amount_ml":250,"away_minutes":0}',
    )

    async with app.state.session_factory() as session:
        await session.delete(await session.get(UserDevice, (old_user.id, "sim-dock-01")))
        await session.commit()

    new_user, _ = await create_app_user(
        app, email="new@test.dev", device_id="sim-dock-01"
    )
    # The new owner bound just now: history before the handover must be hidden.
    async with app.state.session_factory() as session:
        binding = await session.get(UserDevice, (new_user.id, "sim-dock-01"))
        assert binding is not None
        binding.bound_at = utcnow()
        await session.commit()

    mqtt = FakeMqtt()
    publisher = AppStatePublisher(app.state.settings, app.state.session_factory)
    publisher.attach(mqtt)
    await publisher.publish("sim-dock-01")

    topic, payload, _ = mqtt.published[-1]
    assert topic == f"smartbottle/v1/app/u/{new_user.id}/sim-dock-01/state"
    assert payload["drink_events"] == []


@pytest.mark.asyncio
async def test_publisher_clears_retained_on_unbind(app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    user, _ = await create_app_user(app, device_id="sim-dock-01")

    mqtt = FakeMqtt()
    publisher = AppStatePublisher(app.state.settings, app.state.session_factory)
    publisher.attach(mqtt)

    async with app.state.session_factory() as session:
        await session.delete(await session.get(UserDevice, (user.id, "sim-dock-01")))
        await session.commit()

    mqtt.published.clear()
    # Both unbind paths pass the departing owner explicitly.
    await publisher.clear("sim-dock-01", user_id=user.id)

    cleared = {topic for topic, payload, retain in mqtt.published if payload is None and retain}
    assert f"smartbottle/v1/app/u/{user.id}/sim-dock-01/state" in cleared
    assert "smartbottle/v1/app/sim-dock-01/state" in cleared
    assert all(payload is None for _, payload, _ in mqtt.published)

    # Without an owner the publisher also drops the legacy retained topic.
    mqtt.published.clear()
    await publisher.publish("sim-dock-01")
    assert all(payload is None for _, payload, _ in mqtt.published)
