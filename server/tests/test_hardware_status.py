from __future__ import annotations

import pytest

from tests.conftest import (
    FakeDispatcher,
    device_online,
    login,
    message_handler,
    send_mqtt,
)


@pytest.mark.asyncio
async def test_heartbeat_stores_and_exposes_hardware_status(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, device_id="sim-base-01", model="bottle-base-c3")
    await send_mqtt(
        handler,
        "sim-base-01",
        "heartbeat",
        {
            "v": 1,
            "device_id": "sim-base-01",
            "model": "bottle-base-c3",
            "rssi_dbm": -52,
            "uptime_s": 20,
            "free_heap_bytes": 123456,
            "ip": "192.168.1.5",
            "ssid": "home",
            "water_temp_c": 25.5,
            "tds_ppm": 138,
            "turbidity_ntu": 0.8,
            "battery_pct": 86,
        },
    )

    await login(client)
    response = await client.get("/api/v1/admin/devices/sim-base-01")
    assert response.status_code == 200, response.text
    device = response.json()
    assert device["model"] == "bottle-base-c3"
    assert device["water_temp_c"] == 25.5
    assert device["tds_ppm"] == 138
    assert device["turbidity_ntu"] == 0.8
    assert device["battery_pct"] == 86
    assert device["heartbeats"][0]["tds_ppm"] == 138
    assert device["heartbeats"][0]["battery_pct"] == 86


@pytest.mark.asyncio
async def test_hardware_status_is_clamped(client, app) -> None:
    handler = message_handler(app, FakeDispatcher())
    await device_online(handler, device_id="sim-base-02", model="bottle-base-c3")
    await send_mqtt(
        handler,
        "sim-base-02",
        "heartbeat",
        {
            "v": 1,
            "device_id": "sim-base-02",
            "model": "bottle-base-c3",
            "water_temp_c": 999,
            "tds_ppm": 99999,
            "turbidity_ntu": -5,
            "battery_pct": 120,
        },
    )

    await login(client)
    response = await client.get("/api/v1/admin/devices/sim-base-02")
    assert response.status_code == 200, response.text
    device = response.json()
    assert device["water_temp_c"] == 125
    assert device["tds_ppm"] == 5000
    assert device["turbidity_ntu"] == 0
    assert device["battery_pct"] == 100
