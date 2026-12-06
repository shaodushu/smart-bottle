from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class BasePayload(BaseModel):
    model_config = ConfigDict(extra="ignore")

    v: int | None = 1
    device_id: str | None = None


class StatusPayload(BasePayload):
    online: bool = True
    reason: str | None = None
    model: str | None = None
    fw_version: str | None = None
    ip: str | None = None
    ssid: str | None = None
    rssi_dbm: int | None = None
    uptime_s: int | None = None
    free_heap_bytes: int | None = None
    ts: str | None = None


class HeartbeatPayload(BasePayload):
    model: str | None = None
    fw_version: str | None = None
    rssi_dbm: int | None = None
    uptime_s: int | None = None
    free_heap_bytes: int | None = None
    ip: str | None = None
    ssid: str | None = None
    weight_g: int | None = None
    calibration_error_g: float | None = None
    # Optional hardware status. The bottle-base-c3 reports water quality;
    # the desk dock reports distance. All fields are optional so both models
    # can share one heartbeat schema.
    water_temp_c: float | None = None
    tds_ppm: int | None = None
    turbidity_ntu: float | None = None
    battery_pct: int | None = None
    distance_cm: float | None = None
    ts: str | None = None


class HelloPayload(BasePayload):
    model: str | None = None
    fw_version: str | None = None
    chip: str | None = None
    mac: str | None = None
    name: str | None = None
    ts: str | None = None


class CheckPayload(BasePayload):
    current_version: str | None = None
    request_id: str | None = None
    ts: str | None = None


class ProgressPayload(BasePayload):
    task_id: str
    attempt: int = 1
    state: Literal["downloading", "verifying", "applying"]
    progress: int | None = Field(default=None, ge=0, le=100)
    bytes_downloaded: int | None = None
    bytes_total: int | None = None
    message: str | None = None
    ts: str | None = None


class ResultPayload(BasePayload):
    task_id: str
    attempt: int = 1
    state: Literal["success", "failed"]
    from_version: str | None = None
    to_version: str | None = None
    error_code: str | None = None
    error_message: str | None = None
    ts: str | None = None
