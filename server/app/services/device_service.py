from __future__ import annotations

import math
import re
from datetime import datetime, timedelta

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.constants import (
    CAMERA_MODELS,
    FIRMWARE_MODELS,
    DeviceEventType,
    DeviceModel,
    DeviceStatus,
    OfflineReason,
)
from app.core.time import utcnow
from app.db.models import Device, DeviceHeartbeat
from app.services.binding_service import new_bind_code
from app.services.event_service import add_device_event

DEVICE_ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{2,63}$")


def normalize_device_id(raw: str) -> str:
    value = str(raw or "").strip().lower()
    if not DEVICE_ID_RE.fullmatch(value):
        raise HTTPException(
            status_code=422,
            detail="设备 ID 需为 3-64 位小写字母、数字、下划线或中划线",
        )
    return value


def normalize_model(raw: str | None) -> str:
    value = str(raw or "").strip().lower()
    if value in {DeviceModel.DESK_DOCK.value, DeviceModel.BOTTLE_BASE.value}:
        return value
    return DeviceModel.UNKNOWN.value


def apply_reported_model(device: Device, raw: str | None) -> None:
    """记录设备上报型号：超出旧 CHECK 约束的型号存入 hardware_model。"""
    value = str(raw or "").strip().lower()
    if not value:
        return
    device.model = normalize_model(value)
    if value in FIRMWARE_MODELS:
        device.hardware_model = value


def is_camera_device(device: Device) -> bool:
    return (device.hardware_model or device.model) in CAMERA_MODELS


def _clamp_int(value, minimum: int | None = None, maximum: int | None = None) -> int | None:
    if value is None:
        return None
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        return None
    if minimum is not None:
        parsed = max(minimum, parsed)
    if maximum is not None:
        parsed = min(maximum, parsed)
    return parsed


def _clamp_float(
    value, minimum: float | None = None, maximum: float | None = None
) -> float | None:
    if value is None:
        return None
    try:
        parsed = float(value)
    except (TypeError, ValueError):
        return None
    if not math.isfinite(parsed):
        return None
    if minimum is not None:
        parsed = max(minimum, parsed)
    if maximum is not None:
        parsed = min(maximum, parsed)
    return parsed


async def get_or_create_device(
    session: AsyncSession,
    device_id: str,
    model: str | None = None,
) -> tuple[Device, bool]:
    device_id = normalize_device_id(device_id)
    device = await session.get(Device, device_id)
    if device is not None:
        if device.model == DeviceModel.UNKNOWN.value and model:
            device.model = normalize_model(model)
        return device, False

    normalized_model = normalize_model(model)
    now = utcnow()
    device = Device(
        id=device_id,
        name=device_id,
        model=normalized_model,
        online=False,
        offline_reason=OfflineReason.NEVER.value,
        first_seen_at=now,
        created_at=now,
        updated_at=now,
        bind_code=new_bind_code(),
        bind_code_set_at=now,
    )
    session.add(device)
    await session.flush()
    await add_device_event(
        session,
        device_id,
        DeviceEventType.REGISTERED.value,
        "设备首次上报",
        {"model": normalized_model},
    )
    return device, True


def _mark_online(device: Device, now: datetime) -> bool:
    transitioned = not device.online
    if transitioned:
        device.last_online_at = now
    device.online = True
    device.offline_reason = None
    device.last_seen_at = now
    device.updated_at = now
    return transitioned


async def _mark_activated(
    session: AsyncSession, device: Device, now: datetime
) -> bool:
    """First successful report flips a pre-created device to active."""
    if device.status != DeviceStatus.PENDING.value:
        return False
    device.status = DeviceStatus.ACTIVE.value
    device.activated_at = now
    await add_device_event(
        session, device.id, DeviceEventType.ACTIVATED.value, "设备首次连网"
    )
    return True


async def handle_hello(
    session: AsyncSession,
    device_id: str,
    payload: dict,
) -> Device:
    device, _created = await get_or_create_device(session, device_id, payload.get("model"))
    now = utcnow()
    apply_reported_model(device, payload.get("model"))
    if payload.get("fw_version"):
        device.fw_version = str(payload["fw_version"])[:32]
    if payload.get("chip"):
        device.chip = str(payload["chip"])[:32]
    if payload.get("mac"):
        device.mac = str(payload["mac"])[:32]
    if payload.get("name") and device.name == device.id:
        device.name = str(payload["name"])[:128]
    if _mark_online(device, now):
        await add_device_event(session, device.id, DeviceEventType.ONLINE.value, "设备上线")
    await _mark_activated(session, device, now)
    return device


async def handle_heartbeat(
    session: AsyncSession,
    device_id: str,
    payload: dict,
) -> Device:
    device, _created = await get_or_create_device(session, device_id, payload.get("model"))
    now = utcnow()
    apply_reported_model(device, payload.get("model"))

    new_fw = str(payload["fw_version"])[:32] if payload.get("fw_version") else None
    if new_fw and device.fw_version and new_fw != device.fw_version:
        await add_device_event(
            session,
            device.id,
            DeviceEventType.FW_CHANGED.value,
            f"固件版本 {device.fw_version} → {new_fw}",
            {"from": device.fw_version, "to": new_fw},
        )
    if new_fw:
        device.fw_version = new_fw

    device.rssi_dbm = _clamp_int(payload.get("rssi_dbm"), -127, 0)
    device.uptime_s = _clamp_int(payload.get("uptime_s"), 0)
    device.free_heap_bytes = _clamp_int(payload.get("free_heap_bytes"), 0)
    device.ip_address = str(payload["ip"])[:64] if payload.get("ip") else device.ip_address
    device.ssid = str(payload["ssid"])[:64] if payload.get("ssid") else device.ssid
    device.weight_g = _clamp_int(payload.get("weight_g"), 0)
    calibration_error_g = _clamp_float(payload.get("calibration_error_g"), 0, 10000)
    water_temp_c = _clamp_float(payload.get("water_temp_c"), -55, 125)
    tds_ppm = _clamp_int(payload.get("tds_ppm"), 0, 5000)
    tds_active_raw = payload.get("tds_active")
    tds_active = None if tds_active_raw is None else bool(tds_active_raw)
    tds_last_ppm = _clamp_int(payload.get("tds_last_ppm"), 0, 5000)
    turbidity_ntu = _clamp_float(payload.get("turbidity_ntu"), 0, 3000)
    battery_pct = _clamp_int(payload.get("battery_pct"), 0, 100)
    distance_cm = _clamp_float(payload.get("distance_cm"), 0, 500)

    if calibration_error_g is not None:
        device.calibration_error_g = calibration_error_g
    if water_temp_c is not None:
        device.water_temp_c = water_temp_c
    if tds_active is not None:
        device.tds_active = tds_active
    if tds_ppm is not None and (tds_active is None or tds_active):
        device.tds_ppm = tds_ppm
        device.tds_last_ppm = tds_ppm
        device.tds_last_at = now
    elif tds_last_ppm is not None:
        device.tds_last_ppm = tds_last_ppm
    if turbidity_ntu is not None:
        device.turbidity_ntu = turbidity_ntu
    if battery_pct is not None:
        device.battery_pct = battery_pct
    if distance_cm is not None:
        device.distance_cm = distance_cm

    device.last_heartbeat_at = now
    if _mark_online(device, now):
        await add_device_event(session, device.id, DeviceEventType.ONLINE.value, "设备上线")
    await _mark_activated(session, device, now)

    session.add(
        DeviceHeartbeat(
            device_id=device.id,
            received_at=now,
            device_ts=str(payload["ts"])[:64] if payload.get("ts") else None,
            fw_version=new_fw or device.fw_version,
            model=device.model,
            rssi_dbm=device.rssi_dbm,
            uptime_s=device.uptime_s,
            free_heap_bytes=device.free_heap_bytes,
            ip_address=device.ip_address,
            ssid=device.ssid,
            weight_g=device.weight_g,
            calibration_error_g=calibration_error_g,
            water_temp_c=water_temp_c,
            tds_ppm=tds_ppm if tds_active is not False else None,
            turbidity_ntu=turbidity_ntu,
            battery_pct=battery_pct,
            distance_cm=distance_cm,
        )
    )
    return device


async def handle_status(
    session: AsyncSession,
    device_id: str,
    payload: dict,
) -> Device:
    device, _created = await get_or_create_device(session, device_id, payload.get("model"))
    now = utcnow()
    apply_reported_model(device, payload.get("model"))
    if payload.get("fw_version"):
        device.fw_version = str(payload["fw_version"])[:32]
    if payload.get("ip"):
        device.ip_address = str(payload["ip"])[:64]
    if payload.get("ssid"):
        device.ssid = str(payload["ssid"])[:64]
    device.rssi_dbm = _clamp_int(payload.get("rssi_dbm"), -127, 0)
    device.uptime_s = _clamp_int(payload.get("uptime_s"), 0)

    online = bool(payload.get("online", True))
    if online:
        device.last_status_at = now
        if _mark_online(device, now):
            await add_device_event(session, device.id, DeviceEventType.ONLINE.value, "设备上线")
        await _mark_activated(session, device, now)
        return device

    reason = str(payload.get("reason") or OfflineReason.LWT.value)
    # A new connection may race the old session's LWT. Ignore a recent LWT.
    if reason == OfflineReason.LWT.value:
        latest = max(
            [value for value in (device.last_heartbeat_at, device.last_status_at) if value],
            default=None,
        )
        if latest is not None and (now - latest) < timedelta(seconds=5):
            return device

    device.last_status_at = now
    if device.online:
        device.online = False
        device.offline_reason = OfflineReason.LWT.value if reason == "lwt" else reason[:32]
        device.updated_at = now
        await add_device_event(
            session,
            device.id,
            DeviceEventType.OFFLINE.value,
            "设备离线" if reason == "lwt" else f"设备离线（{reason}）",
            {"reason": reason},
        )
    return device


async def _stale_devices(
    session: AsyncSession,
    settings: Settings,
) -> list[Device]:
    cutoff = utcnow() - timedelta(seconds=settings.device_offline_after_seconds)
    result = await session.execute(
        select(Device).where(
            Device.online.is_(True),
            (Device.last_seen_at.is_(None)) | (Device.last_seen_at < cutoff),
        )
    )
    return list(result.scalars())


async def stale_device_ids(
    session: AsyncSession,
    settings: Settings,
) -> list[str]:
    return [device.id for device in await _stale_devices(session, settings)]


async def mark_stale_devices_offline(
    session: AsyncSession,
    settings: Settings,
) -> int:
    now = utcnow()
    devices = await _stale_devices(session, settings)
    for device in devices:
        device.online = False
        device.offline_reason = OfflineReason.STALE.value
        device.updated_at = now
        await add_device_event(
            session,
            device.id,
            DeviceEventType.OFFLINE.value,
            f"{settings.device_offline_after_seconds} 秒无心跳，设备离线",
            {"reason": OfflineReason.STALE.value},
        )
    return len(devices)


async def mark_all_offline_on_startup(session: AsyncSession) -> int:
    now = utcnow()
    result = await session.execute(select(Device).where(Device.online.is_(True)))
    devices = list(result.scalars())
    for device in devices:
        device.online = False
        device.offline_reason = OfflineReason.BACKEND_START.value
        device.updated_at = now
    return len(devices)
