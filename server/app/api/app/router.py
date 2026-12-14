from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.responses import Response
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    AppAuthContext,
    device_owned_or_404,
    get_session,
    require_app_user,
)
from app.core.config import Settings
from app.core.constants import DeviceEventType, DeviceStatus
from app.core.security import normalize_bind_code
from app.core.time import utcnow
from app.db.models import Device, UserDevice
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
from app.schemas.auth_app import BindDeviceIn
from app.schemas.provisioning import ClaimCodeOut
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
from app.services.binding_service import rotate_bind_code
from app.services.command_service import CommandBroker
from app.services.device_service import normalize_device_id
from app.services.event_service import add_device_event
from app.services.provisioning_service import request_claim_code, verify_claim_code

router = APIRouter(prefix="/api/v1/app", tags=["app"])


def _offset(value: int | None, settings: Settings) -> int:
    offset = settings.app_timezone_offset_minutes if value is None else value
    return max(-720, min(840, offset))


def _user_name(auth: AppAuthContext) -> str:
    return auth.user.display_name or auth.user.email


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
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> list[DeviceOptionOut]:
    return await device_options(session, auth.user.id)


@router.post("/devices/{device_id}/claim-code", response_model=ClaimCodeOut, status_code=202)
async def request_device_claim_code(
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> ClaimCodeOut:
    await request_claim_code(
        session,
        auth.settings,
        device_id=device_id,
        user_email=auth.user.email,
        user_id=auth.user.id,
    )
    return ClaimCodeOut(message="认领码已发送到账号邮箱")


@router.post("/devices/bind", response_model=AppDeviceOut)
async def bind_device(
    request: Request,
    payload: BindDeviceIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> AppDeviceOut:
    normalized = normalize_device_id(payload.device_id)
    device = await session.get(Device, normalized)
    if device is None or device.status in (
        DeviceStatus.DISABLED.value,
        DeviceStatus.RETIRED.value,
    ):
        raise HTTPException(status_code=404, detail="设备不存在或绑定码错误")

    now = utcnow()
    existing = await session.get(UserDevice, (auth.user.id, device.id))
    if existing is not None:
        # Already ours: re-binding is a no-op, no code needed.
        return app_device(device, now)

    owner = await session.scalar(
        select(UserDevice.user_id).where(UserDevice.device_id == device.id)
    )
    if owner is not None:
        raise HTTPException(status_code=409, detail="设备已被其他账号绑定")

    if device.claim_required or device.claim_code_hash:
        if not await verify_claim_code(
            session, auth.settings, device=device, code=payload.bind_code
        ):
            await session.commit()
            raise HTTPException(status_code=404, detail="设备不存在或绑定码错误")
    elif (
        not device.bind_code
        or normalize_bind_code(device.bind_code) != normalize_bind_code(payload.bind_code)
    ):
        raise HTTPException(status_code=404, detail="设备不存在或绑定码错误")

    session.add(UserDevice(user_id=auth.user.id, device_id=device.id, bound_at=now))
    await add_device_event(
        session,
        device.id,
        DeviceEventType.BOUND.value,
        message=f"绑定到账号 {auth.user.email}",
        meta={"user_id": auth.user.id},
    )
    device.status = DeviceStatus.BOUND.value
    if device.claim_required:
        device.bind_code = None
        device.bind_code_set_at = None
    else:
        await rotate_bind_code(session, device)
    await session.commit()
    await _publish_state(request, device.id)
    return app_device(device, now)


@router.delete("/devices/{device_id}", status_code=204)
async def unbind_device(
    request: Request,
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> Response:
    device, binding = await device_owned_or_404(session, auth.user.id, device_id)
    await session.delete(binding)
    await add_device_event(
        session,
        device.id,
        DeviceEventType.UNBOUND.value,
        message=f"账号 {auth.user.email} 解绑",
        meta={"user_id": auth.user.id},
    )
    if device.claim_required:
        device.claim_code_hash = None
        device.claim_code_expires_at = None
        device.claim_code_sent_at = None
        device.claim_code_attempts = 0
        device.bind_code = None
        device.bind_code_set_at = None
    else:
        await rotate_bind_code(session, device)
    if device.status == DeviceStatus.BOUND.value:
        device.status = DeviceStatus.ACTIVE.value
    await session.commit()

    publisher = getattr(request.app.state, "app_state_publisher", None)
    if publisher is not None:
        await publisher.clear(device.id, user_id=auth.user.id)
    return Response(status_code=204)


@router.get("/devices/{device_id}", response_model=AppDeviceOut)
async def get_device(
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> AppDeviceOut:
    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    return app_device(device, utcnow())


@router.get("/bootstrap", response_model=BootstrapOut)
async def bootstrap(
    request: Request,
    device_id: str,
    tz_offset_minutes: int | None = None,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> BootstrapOut:
    device, binding = await device_owned_or_404(session, auth.user.id, device_id)
    result = await build_bootstrap(
        session,
        device.id,
        offset_minutes=_offset(tz_offset_minutes, auth.settings),
        user_name=_user_name(auth),
        posture_interval_minutes=auth.settings.posture_interval_minutes,
        drink_cap=auth.settings.drink_daily_cap,
        posture_cap=auth.settings.posture_daily_cap,
        history_since=binding.bound_at,
    )
    await session.commit()
    await _publish_state(request, device.id)
    return result


@router.put("/settings", response_model=AppSettingsIn)
async def put_settings(
    request: Request,
    payload: SettingsUpdateIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> AppSettingsIn:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
    row = await update_settings(session, device.id, payload.settings)
    await session.commit()
    await _publish_settings(request, session, device.id, auth.settings)
    await session.commit()
    await _publish_state(request, device.id)
    return settings_model(row)


@router.get("/drink/days", response_model=list[DrinkDayOut])
async def list_drink_days(
    device_id: str,
    count: int = Query(default=7, ge=1, le=30),
    tz_offset_minutes: int | None = None,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> list[DrinkDayOut]:
    device, binding = await device_owned_or_404(session, auth.user.id, device_id)
    row = await get_settings_or_default(session, device.id, utcnow())
    return await drink_days(
        session,
        device.id,
        count,
        _offset(tz_offset_minutes, auth.settings),
        settings_model(row).drink_goal,
        history_since=binding.bound_at,
    )


@router.get("/water", response_model=list[WaterReadingOut])
async def list_water(
    device_id: str,
    limit: int = Query(default=20, ge=1, le=100),
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> list[WaterReadingOut]:
    device, binding = await device_owned_or_404(session, auth.user.id, device_id)
    row = await get_settings_or_default(session, device.id, utcnow())
    model = settings_model(row)
    return await water_readings(
        session,
        device.id,
        limit,
        model.water_low,
        model.water_high,
        history_since=binding.bound_at,
    )


@router.post("/water/measure", response_model=WaterReadingOut)
async def measure_water(
    request: Request,
    payload: WaterMeasureIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> WaterReadingOut:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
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
    auth: AppAuthContext = Depends(require_app_user),
) -> PostureDayOut:
    device, binding = await device_owned_or_404(session, auth.user.id, device_id)
    return await posture_today(
        session,
        device.id,
        _offset(tz_offset_minutes, auth.settings),
        history_since=binding.bound_at,
    )


@router.post("/posture/check")
async def check_posture(
    request: Request,
    payload: PostureCheckIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> dict:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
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
    auth: AppAuthContext = Depends(require_app_user),
) -> ReminderSummaryOut:
    device, binding = await device_owned_or_404(session, auth.user.id, device_id)
    row = await get_or_create_settings(session, device.id)
    result = await reminder_summary(
        session,
        device.id,
        row,
        _offset(tz_offset_minutes, auth.settings),
        auth.settings.posture_interval_minutes,
        auth.settings.drink_daily_cap,
        auth.settings.posture_daily_cap,
        history_since=binding.bound_at,
    )
    await session.commit()
    return result


@router.get("/voices", response_model=VoiceLibraryOut)
async def get_voices(
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> VoiceLibraryOut:
    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    result = await voice_library(session, device.id)
    await session.commit()
    return result


@router.post("/voices", response_model=VoiceClipOut)
async def create_voice(
    request: Request,
    payload: VoiceAddIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> VoiceClipOut:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
    clip = await add_voice(session, device.id, payload)
    await session.commit()
    await _publish_settings(request, session, device.id, auth.settings)
    await session.commit()
    return clip


@router.post("/voices/select", response_model=VoiceLibraryOut)
async def choose_voice(
    request: Request,
    payload: VoiceSelectIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> VoiceLibraryOut:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
    await select_voice(session, device.id, payload.scene, payload.clip_id)
    await session.commit()
    await _publish_settings(request, session, device.id, auth.settings)
    await session.commit()
    return await voice_library(session, device.id)


@router.post("/voices/reset", response_model=VoiceLibraryOut)
async def restore_voice(
    request: Request,
    payload: VoiceResetIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> VoiceLibraryOut:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
    await reset_voice(session, device.id, payload.scene)
    await session.commit()
    await _publish_settings(request, session, device.id, auth.settings)
    await session.commit()
    return await voice_library(session, device.id)


@router.delete("/voices/{clip_id}", response_model=VoiceLibraryOut)
async def remove_voice(
    request: Request,
    clip_id: str,
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> VoiceLibraryOut:
    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    await delete_voice(session, device.id, clip_id)
    await session.commit()
    await _publish_settings(request, session, device.id, auth.settings)
    await session.commit()
    return await voice_library(session, device.id)
