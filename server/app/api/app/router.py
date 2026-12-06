from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, require_app_token
from app.core.config import Settings
from app.core.time import utcnow
from app.db.models import Device
from app.mqtt.topics import topic_for
from app.schemas.app import (
    AppDeviceOut,
    AppSettingsIn,
    BootstrapOut,
    DeviceOptionOut,
    DrinkDayOut,
    PostureCheckIn,
    PostureDayOut,
    PostureRecordOut,
    ReminderSummaryOut,
    SettingsUpdateIn,
    VoiceAddIn,
    VoiceClipOut,
    VoiceLibraryOut,
    VoiceResetIn,
    VoiceSelectIn,
    WaterMeasureIn,
    WaterReadingOut,
)
from app.services.app_service import (
    _clamp_float,
    _clamp_int,
    add_voice,
    app_device,
    build_bootstrap,
    delete_voice,
    device_options,
    drink_days,
    get_or_create_settings,
    get_settings_or_default,
    posture_today,
    record_posture,
    reminder_summary,
    reset_voice,
    select_voice,
    selected_voice_id,
    settings_model,
    update_settings,
    voice_library,
    water_grade,
    water_readings,
)
from app.services.command_service import CommandBroker
from app.services.device_service import normalize_device_id

router = APIRouter(prefix="/api/v1/app", tags=["app"])


def _offset(value: int | None, settings: Settings) -> int:
    offset = settings.app_timezone_offset_minutes if value is None else value
    return max(-720, min(840, offset))


async def _device_or_404(session: AsyncSession, device_id: str) -> Device:
    normalized = normalize_device_id(device_id)
    device = await session.get(Device, normalized)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    return device


def _broker(request: Request) -> CommandBroker:
    broker = getattr(request.app.state, "command_broker", None)
    if broker is None:
        raise HTTPException(status_code=503, detail="设备命令服务未启用")
    return broker


async def _publish_settings(
    request: Request,
    session: AsyncSession,
    device_id: str,
    settings: Settings,
) -> None:
    mqtt = getattr(request.app.state, "mqtt", None)
    if mqtt is None or not mqtt.is_connected:
        return
    row = await get_settings_or_default(session, device_id, utcnow())
    voices = {
        scene: await selected_voice_id(session, device_id, scene)
        for scene in ("drink", "posture")
    }
    await mqtt.publish(
        topic_for(settings, device_id, "settings"),
        {
            "v": 1,
            "type": "settings",
            "settings": settings_model(row).model_dump(),
            "voices": voices,
            "issued_at": utcnow().isoformat(),
        },
        retain=True,
    )


async def _publish_state(request: Request, device_id: str) -> None:
    publisher = getattr(request.app.state, "app_state_publisher", None)
    if publisher is not None:
        await publisher.publish(device_id)


@router.get("/devices", response_model=list[DeviceOptionOut])
async def list_devices(
    request: Request,
    session: AsyncSession = Depends(get_session),
    _settings: Settings = Depends(require_app_token),
) -> list[DeviceOptionOut]:
    return await device_options(session)


@router.get("/devices/{device_id}", response_model=AppDeviceOut)
async def get_device(
    device_id: str,
    session: AsyncSession = Depends(get_session),
    _settings: Settings = Depends(require_app_token),
) -> AppDeviceOut:
    device = await _device_or_404(session, device_id)
    return app_device(device, utcnow())


@router.get("/bootstrap", response_model=BootstrapOut)
async def bootstrap(
    request: Request,
    device_id: str,
    tz_offset_minutes: int | None = None,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> BootstrapOut:
    device = await _device_or_404(session, device_id)
    result = await build_bootstrap(
        session,
        device.id,
        offset_minutes=_offset(tz_offset_minutes, settings),
        user_name=settings.app_user_name,
        posture_interval_minutes=settings.posture_interval_minutes,
        drink_cap=settings.drink_daily_cap,
        posture_cap=settings.posture_daily_cap,
    )
    await session.commit()
    await _publish_state(request, device.id)
    return result


@router.put("/settings", response_model=AppSettingsIn)
async def put_settings(
    request: Request,
    payload: SettingsUpdateIn,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> AppSettingsIn:
    device = await _device_or_404(session, payload.device_id)
    row = await update_settings(session, device.id, payload.settings)
    await session.commit()
    await _publish_settings(request, session, device.id, settings)
    await session.commit()
    await _publish_state(request, device.id)
    return settings_model(row)


@router.get("/drink/days", response_model=list[DrinkDayOut])
async def list_drink_days(
    device_id: str,
    count: int = Query(default=7, ge=1, le=30),
    tz_offset_minutes: int | None = None,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> list[DrinkDayOut]:
    device = await _device_or_404(session, device_id)
    row = await get_settings_or_default(
        session, device.id, utcnow()
    )
    return await drink_days(
        session,
        device.id,
        count,
        _offset(tz_offset_minutes, settings),
        settings_model(row).drink_goal,
    )


@router.get("/water", response_model=list[WaterReadingOut])
async def list_water(
    device_id: str,
    limit: int = Query(default=20, ge=1, le=100),
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> list[WaterReadingOut]:
    device = await _device_or_404(session, device_id)
    row = await get_settings_or_default(session, device.id, utcnow())
    model = settings_model(row)
    return await water_readings(
        session, device.id, limit, model.water_low, model.water_high
    )


@router.post("/water/measure", response_model=WaterReadingOut)
async def measure_water(
    request: Request,
    payload: WaterMeasureIn,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> WaterReadingOut:
    device = await _device_or_404(session, payload.device_id)
    if not device.online:
        raise HTTPException(status_code=409, detail="设备离线，测不了")
    if payload.low >= payload.high:
        raise HTTPException(status_code=422, detail="水质上限必须大于下限")
    broker = _broker(request)
    try:
        result = await broker.request(device.id, "measure_water")
    except TimeoutError as exc:
        raise HTTPException(status_code=504, detail="设备没有响应，靠近一点再试") from exc
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=503, detail="MQTT 未连接，稍后再试") from exc
    data = result.get("data") or {}
    if not result.get("ok") or "ppm" not in data:
        raise HTTPException(
            status_code=502,
            detail=str(result.get("error") or "设备测量失败"),
        )
    ppm = _clamp_int(data.get("ppm"), 0, 5000)
    return WaterReadingOut(
        time=utcnow(),
        ppm=ppm,
        grade=water_grade(ppm, payload.low, payload.high),  # type: ignore[arg-type]
    )


@router.get("/posture", response_model=PostureDayOut)
async def list_posture(
    device_id: str,
    tz_offset_minutes: int | None = None,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> PostureDayOut:
    device = await _device_or_404(session, device_id)
    return await posture_today(
        session,
        device.id,
        _offset(tz_offset_minutes, settings),
    )


@router.post("/posture/check")
async def check_posture(
    request: Request,
    payload: PostureCheckIn,
    session: AsyncSession = Depends(get_session),
    _settings: Settings = Depends(require_app_token),
) -> dict:
    device = await _device_or_404(session, payload.device_id)
    if not device.online:
        raise HTTPException(status_code=409, detail="设备离线，抽不了")
    broker = _broker(request)
    try:
        result = await broker.request(device.id, "posture_check")
    except TimeoutError as exc:
        raise HTTPException(status_code=504, detail="抽查超时，稍后再试") from exc
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=503, detail="MQTT 未连接，稍后再试") from exc
    data = result.get("data") or {}
    if not result.get("ok"):
        raise HTTPException(status_code=502, detail=str(result.get("error") or "抽查失败"))
    kind = str(data.get("result") or "")
    if kind not in {"upright", "slouch"}:
        return {"record": None}
    now = utcnow()
    record = PostureRecordOut(
        time=now,
        result=kind,  # type: ignore[arg-type]
        score=_clamp_int(data.get("score"), 0, 100),
        confidence=_clamp_float(data.get("confidence"), 0, 1),
    )
    # The MQTT handler already persists the record; this keeps the response
    # consistent even if the result arrived without a waiter.
    await record_posture(
        session,
        device_id=device.id,
        record_id=result.get("request_id") or f"posture-{int(now.timestamp())}",
        kind=kind,
        score=record.score,
        confidence=record.confidence,
        occurred_at=now,
        received_at=now,
    )
    await session.commit()
    return {"record": record.model_dump(mode="json")}


@router.get("/reminders", response_model=ReminderSummaryOut)
async def get_reminders(
    device_id: str,
    tz_offset_minutes: int | None = None,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> ReminderSummaryOut:
    device = await _device_or_404(session, device_id)
    row = await get_or_create_settings(session, device.id)
    result = await reminder_summary(
        session,
        device.id,
        row,
        _offset(tz_offset_minutes, settings),
        settings.posture_interval_minutes,
        settings.drink_daily_cap,
        settings.posture_daily_cap,
    )
    await session.commit()
    return result


@router.get("/voices", response_model=VoiceLibraryOut)
async def get_voices(
    device_id: str,
    session: AsyncSession = Depends(get_session),
    _settings: Settings = Depends(require_app_token),
) -> VoiceLibraryOut:
    device = await _device_or_404(session, device_id)
    result = await voice_library(session, device.id)
    await session.commit()
    return result


@router.post("/voices", response_model=VoiceClipOut)
async def create_voice(
    request: Request,
    payload: VoiceAddIn,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> VoiceClipOut:
    device = await _device_or_404(session, payload.device_id)
    clip = await add_voice(session, device.id, payload)
    await session.commit()
    await _publish_settings(request, session, device.id, settings)
    await session.commit()
    return clip


@router.post("/voices/select", response_model=VoiceLibraryOut)
async def choose_voice(
    request: Request,
    payload: VoiceSelectIn,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> VoiceLibraryOut:
    device = await _device_or_404(session, payload.device_id)
    await select_voice(session, device.id, payload.scene, payload.clip_id)
    await session.commit()
    await _publish_settings(request, session, device.id, settings)
    await session.commit()
    return await voice_library(session, device.id)


@router.post("/voices/reset", response_model=VoiceLibraryOut)
async def restore_voice(
    request: Request,
    payload: VoiceResetIn,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> VoiceLibraryOut:
    device = await _device_or_404(session, payload.device_id)
    await reset_voice(session, device.id, payload.scene)
    await session.commit()
    await _publish_settings(request, session, device.id, settings)
    await session.commit()
    return await voice_library(session, device.id)


@router.delete("/voices/{clip_id}", response_model=VoiceLibraryOut)
async def remove_voice(
    request: Request,
    clip_id: str,
    device_id: str,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_app_token),
) -> VoiceLibraryOut:
    device = await _device_or_404(session, device_id)
    await delete_voice(session, device.id, clip_id)
    await session.commit()
    await _publish_settings(request, session, device.id, settings)
    await session.commit()
    return await voice_library(session, device.id)
