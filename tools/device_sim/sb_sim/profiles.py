from __future__ import annotations

from dataclasses import dataclass
from datetime import UTC, datetime

TOPIC_PREFIX = "smartbottle/v1/devices"

# Heartbeat/lab field order is part of the wire format; keep it stable.
WATER_FIELD_ORDER = ("water_temp_c", "tds_ppm", "turbidity_ntu", "battery_pct")


@dataclass(frozen=True)
class DeviceProfile:
    """Static identity of a simulated device model."""

    model: str
    chip: str
    default_name: str
    has_weight: bool
    has_water: bool
    # A real TDS-only bridge must not advertise the simulator's turbidity or
    # battery placeholders. Profiles default to all water fields.
    water_fields: frozenset[str] = frozenset(WATER_FIELD_ORDER)


PROFILES: dict[str, DeviceProfile] = {
    "desk-dock-s3": DeviceProfile(
        model="desk-dock-s3",
        chip="esp32s3",
        default_name="模拟桌面基座",
        has_weight=True,
        # The real dock sketch also reports water temp/TDS/turbidity, so one
        # bound device can cover both weight and water in the app demo.
        has_water=True,
    ),
    "bottle-base-c3": DeviceProfile(
        model="bottle-base-c3",
        chip="esp32c3",
        default_name="模拟检测底座",
        has_weight=False,
        has_water=True,
    ),
}


def get_profile(model: str | None) -> DeviceProfile:
    """Return a known profile, or a conservative fallback for unknown models."""

    value = str(model or "").strip()
    if value in PROFILES:
        return PROFILES[value]
    return DeviceProfile(
        model=value or "unknown",
        chip="unknown",
        default_name=f"模拟设备 {value or 'unknown'}",
        has_weight=False,
        has_water=False,
    )


@dataclass
class Telemetry:
    """Values a simulated device reports. Units match the MQTT contract."""

    weight_g: int = 412
    calibration_error_g: float = 1.2
    water_temp_c: float = 25.0
    tds_ppm: int = 138
    turbidity_ntu: float = 0.8
    battery_pct: int = 86
    # TDS 探头是否浸在水中。false = 暂未开启检测（页面显示最近一次数据）。
    tds_active: bool = True
    tds_last_ppm: int | None = None
    tds_last_at: str = ""
    # 该设备是否接了 TDS 探头（接了就上报 tds_active 状态）
    tds_configured: bool = False


def iso_now() -> str:
    return datetime.now(UTC).isoformat()


def build_hello(
    *,
    device_id: str,
    profile: DeviceProfile,
    firmware: str,
    name: str | None,
    mac: str,
    ts: str | None = None,
) -> dict:
    return {
        "v": 1,
        "device_id": device_id,
        "model": profile.model,
        "fw_version": firmware,
        "chip": profile.chip,
        "mac": mac,
        "name": name or profile.default_name,
        "ts": ts or iso_now(),
    }


def build_status(
    *,
    device_id: str,
    profile: DeviceProfile,
    firmware: str,
    online: bool,
    ip: str,
    ssid: str,
    rssi_dbm: int,
    uptime_s: int,
    ts: str | None = None,
    reason: str | None = None,
) -> dict:
    payload = {
        "v": 1,
        "device_id": device_id,
        "online": online,
        "model": profile.model,
        "fw_version": firmware,
        "ip": ip,
        "ssid": ssid,
        "rssi_dbm": rssi_dbm,
        "uptime_s": uptime_s,
        "ts": ts or iso_now(),
    }
    if reason:
        payload["reason"] = reason
    return payload


def build_heartbeat(
    *,
    device_id: str,
    profile: DeviceProfile,
    firmware: str,
    telemetry: Telemetry,
    rssi_dbm: int,
    uptime_s: int,
    free_heap_bytes: int,
    ip: str,
    ssid: str,
    ts: str | None = None,
) -> dict:
    payload = {
        "v": 1,
        "device_id": device_id,
        "model": profile.model,
        "fw_version": firmware,
        "rssi_dbm": rssi_dbm,
        "uptime_s": uptime_s,
        "free_heap_bytes": free_heap_bytes,
        "ip": ip,
        "ssid": ssid,
        "ts": ts or iso_now(),
    }
    if profile.has_weight:
        payload["weight_g"] = telemetry.weight_g
        payload["calibration_error_g"] = telemetry.calibration_error_g
    if profile.has_water:
        for field in WATER_FIELD_ORDER:
            if field in profile.water_fields:
                payload[field] = getattr(telemetry, field)
    elif profile.water_fields:
        pass
    # TDS 探头状态：false = 不在水里 → 后端不记录、App 显示「暂未开启检测」。
    # 注意：这是「状态」不是测量值，即使还没测到有效水质也要上报。
    if telemetry.tds_configured:
        payload["tds_active"] = bool(telemetry.tds_active)
        if telemetry.tds_last_ppm is not None:
            payload["tds_last_ppm"] = int(telemetry.tds_last_ppm)
        if telemetry.tds_last_at:
            payload["tds_last_at"] = telemetry.tds_last_at
    return payload


def build_lab_telemetry(
    *,
    device_id: str,
    profile: DeviceProfile,
    telemetry: Telemetry,
    ts: str | None = None,
) -> dict:
    readings: dict[str, int | float] = {}
    if profile.has_weight:
        readings["weight_g"] = telemetry.weight_g
        readings["calibration_error_g"] = telemetry.calibration_error_g
    if profile.has_water:
        for field in WATER_FIELD_ORDER:
            if field in profile.water_fields:
                readings[field] = getattr(telemetry, field)
    return {
        "v": 1,
        "device_id": device_id,
        "model": profile.model,
        "ts": ts or iso_now(),
        "readings": readings,
    }
