from __future__ import annotations

import pytest

from tests.conftest import (
    APP_USER_NAME,
    FakeDispatcher,
    app_headers,
    create_app_user,
    device_online,
    login,
    message_handler,
    send_mqtt,
)


class FakeBroker:
    def __init__(self) -> None:
        self.calls: list[tuple[str, str, dict]] = []

    async def request(self, device_id: str, command_type: str, **kwargs):
        self.calls.append((device_id, command_type, kwargs))
        if command_type == "measure_water":
            return {
                "ok": True,
                "type": command_type,
                "request_id": "cmd-water-1",
                "data": {"ppm": 168, "water_temp_c": 24.5, "turbidity_ntu": 0.7},
                "error": None,
            }
        if command_type == "tare_weight":
            return {
                "ok": True,
                "type": command_type,
                "request_id": "cmd-tare-1",
                "data": {"weight_g": 0, "offset": 414186},
                "error": None,
            }
        if command_type == "calibrate_weight":
            return {
                "ok": True,
                "type": command_type,
                "request_id": "cmd-cal-1",
                "data": {"weight_g": 200, "scale": 401.39, "offset": 414186},
                "error": None,
            }
        return {
            "ok": True,
            "type": command_type,
            "request_id": "cmd-posture-1",
            "data": {"result": "upright", "score": 91, "confidence": 0.93},
            "error": None,
        }


@pytest.mark.asyncio
async def test_app_api_requires_token_and_lists_devices(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    _, token = await create_app_user(app, device_id="sim-dock-01")

    unauthorized = await client.get("/api/v1/app/devices")
    assert unauthorized.status_code == 401
    bad_token = await client.get(
        "/api/v1/app/devices", headers=app_headers("not-a-real-token")
    )
    assert bad_token.status_code == 401

    response = await client.get("/api/v1/app/devices", headers=app_headers(token))
    assert response.status_code == 200, response.text
    items = response.json()
    assert any(item["id"] == "sim-dock-01" for item in items)
    assert items[0]["online"] is True


@pytest.mark.asyncio
async def test_app_bootstrap_settings_and_business_data(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    await send_mqtt(
        handler,
        "sim-dock-01",
        "drink",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "event_id": "drink-1",
            "kind": "drank",
            "amount_ml": 120,
        },
    )
    await send_mqtt(
        handler,
        "sim-dock-01",
        "posture",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "record_id": "posture-1",
            "kind": "upright",
            "score": 88,
            "confidence": 0.92,
        },
    )
    await send_mqtt(
        handler,
        "sim-dock-01",
        "water",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "measurement_id": "water-1",
            "ppm": 138,
            "water_temp_c": 25.1,
            "turbidity_ntu": 0.8,
        },
    )

    _, token = await create_app_user(app, device_id="sim-dock-01")
    headers = app_headers(token)
    response = await client.get(
        "/api/v1/app/bootstrap",
        params={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["user"]["name"] == APP_USER_NAME
    assert body["device"]["id"] == "sim-dock-01"
    assert body["device"]["online"] is True
    assert body["settings"]["drink_goal"] == 8
    assert any(
        event["type"] == "drank"
        for day in body["drink_days"]
        for event in day["events"]
    )
    assert body["posture_today"]["records"][0]["result"] == "upright"
    assert body["water_readings"][0]["ppm"] == 138
    assert body["voices"]["current_ids"]["drink"]

    updated = await client.put(
        "/api/v1/app/settings",
        json={
            "device_id": "sim-dock-01",
            "settings": {
                "drink_goal": 6,
                "water_low": 200,
                "water_high": 400,
            },
        },
        headers=headers,
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()["drink_goal"] == 6

    bootstrap2 = await client.get(
        "/api/v1/app/bootstrap",
        params={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert bootstrap2.json()["settings"]["drink_goal"] == 6


@pytest.mark.asyncio
async def test_app_voice_library_and_reminders(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    await send_mqtt(
        handler,
        "sim-dock-01",
        "reminder",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "request_id": "rem-1",
            "scene": "drink",
            "action": "spoken",
        },
    )

    _, token = await create_app_user(app, device_id="sim-dock-01")
    headers = app_headers(token)
    voices = await client.get(
        "/api/v1/app/voices",
        params={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert voices.status_code == 200, voices.text
    library = voices.json()
    assert len(library["clips"]["drink"]) >= 2
    assert len(library["clips"]["posture"]) >= 2

    added = await client.post(
        "/api/v1/app/voices",
        json={
            "device_id": "sim-dock-01",
            "scene": "drink",
            "source": "text",
            "text": "该喝水了",
            "duration_seconds": 6.0,
        },
        headers=headers,
    )
    assert added.status_code == 200, added.text
    clip = added.json()
    assert clip["name"].startswith("该喝水了")

    selected = await client.post(
        "/api/v1/app/voices/select",
        json={"device_id": "sim-dock-01", "scene": "drink", "clip_id": clip["id"]},
        headers=headers,
    )
    assert selected.status_code == 200, selected.text
    assert selected.json()["current_ids"]["drink"] == clip["id"]

    removed = await client.delete(
        f"/api/v1/app/voices/{clip['id']}",
        params={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert removed.status_code == 200, removed.text
    builtin_id = library["clips"]["drink"][0]["id"]
    forbidden = await client.delete(
        f"/api/v1/app/voices/{builtin_id}",
        params={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert forbidden.status_code == 400

    reminders = await client.get(
        "/api/v1/app/reminders",
        params={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert reminders.status_code == 200, reminders.text
    assert reminders.json()["today_count"] == 1
    assert reminders.json()["last_scene_label"] == "喝水"


@pytest.mark.asyncio
async def test_app_measure_and_posture_check(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    _, token = await create_app_user(app, device_id="sim-dock-01")
    headers = app_headers(token)
    app.state.command_broker = FakeBroker()

    measured = await client.post(
        "/api/v1/app/water/measure",
        json={"device_id": "sim-dock-01", "low": 300, "high": 500},
        headers=headers,
    )
    assert measured.status_code == 200, measured.text
    assert measured.json()["ppm"] == 168
    assert measured.json()["grade"] == "good"

    checked = await client.post(
        "/api/v1/app/posture/check",
        json={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert checked.status_code == 200, checked.text
    assert checked.json()["record"]["result"] == "upright"
    assert checked.json()["record"]["score"] == 91

    broker = app.state.command_broker
    broker.calls.clear()
    tared = await client.post(
        "/api/v1/app/weight/tare",
        json={"device_id": "sim-dock-01"},
        headers=headers,
    )
    assert tared.status_code == 200, tared.text
    assert tared.json() == {
        "ok": True,
        "weight_g": 0,
        "scale": None,
        "offset": 414186,
    }
    calibrated = await client.post(
        "/api/v1/app/weight/calibrate",
        json={"device_id": "sim-dock-01", "known_g": 200},
        headers=headers,
    )
    assert calibrated.status_code == 200, calibrated.text
    assert calibrated.json()["weight_g"] == 200
    assert calibrated.json()["scale"] == 401.39
    assert broker.calls[-1][1] == "calibrate_weight"
    assert broker.calls[-1][2]["params"] == {"known_g": 200.0}
    too_small = await client.post(
        "/api/v1/app/weight/calibrate",
        json={"device_id": "sim-dock-01", "known_g": 5},
        headers=headers,
    )
    assert too_small.status_code == 422


@pytest.mark.asyncio
async def test_admin_device_detail_includes_business_data(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    await send_mqtt(
        handler,
        "sim-dock-01",
        "drink",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "event_id": "drink-admin-1",
            "kind": "drank",
            "amount_ml": 140,
        },
    )
    await send_mqtt(
        handler,
        "sim-dock-01",
        "posture",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "record_id": "posture-admin-1",
            "kind": "slouch",
            "score": 58,
            "confidence": 0.9,
        },
    )
    await send_mqtt(
        handler,
        "sim-dock-01",
        "water",
        {
            "v": 1,
            "device_id": "sim-dock-01",
            "measurement_id": "water-admin-1",
            "ppm": 188,
        },
    )
    await login(client)
    response = await client.get("/api/v1/admin/devices/sim-dock-01")
    assert response.status_code == 200, response.text
    detail = response.json()
    assert detail["business"]["drink_count_today"] == 1
    assert detail["business"]["drink_ml_today"] == 140
    assert detail["business"]["posture_checks_today"] == 1
    assert detail["business"]["last_water_ppm"] == 188
    kinds = {item["kind"] for item in detail["recent_activity"]}
    assert {"drink", "posture", "water"} <= kinds


@pytest.mark.asyncio
async def test_app_api_rejects_devices_owned_by_someone_else(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, "sim-dock-01")
    other_user, _ = await create_app_user(app, device_id="sim-dock-01")
    _, stranger_token = await create_app_user(
        app, email="stranger@test.dev", display_name="路人"
    )
    headers = app_headers(stranger_token)

    for path in (
        "/api/v1/app/bootstrap",
        "/api/v1/app/drink/days",
        "/api/v1/app/water",
        "/api/v1/app/posture",
        "/api/v1/app/reminders",
        "/api/v1/app/voices",
        "/api/v1/app/devices/sim-dock-01",
    ):
        response = await client.get(
            path, params={"device_id": "sim-dock-01"}, headers=headers
        )
        assert response.status_code == 404, (path, response.text)
        assert "未绑定" in response.json()["detail"]

    listed = await client.get("/api/v1/app/devices", headers=headers)
    assert listed.status_code == 200
    assert listed.json() == []

    settings_denied = await client.put(
        "/api/v1/app/settings",
        json={"device_id": "sim-dock-01", "settings": {"drink_goal": 5}},
        headers=headers,
    )
    assert settings_denied.status_code == 404
