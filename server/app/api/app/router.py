from __future__ import annotations

from io import BytesIO
import wave

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Query,
    Request,
    UploadFile,
)
from fastapi.responses import FileResponse, Response
import asyncio
from uuid import uuid4

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    AppAuthContext,
    device_owned_or_404,
    get_session,
    get_settings_dep,
    require_app_user,
)
from app.core.config import Settings
from app.core.constants import DeviceEventType, DeviceStatus
from app.core.security import normalize_bind_code
from app.core.time import utcnow
from app.core.wifi_crypto import decrypt_wifi_password, encrypt_wifi_password
from app.db.models import Device, PostureRecord, UserDevice, UserWifiConfig, VoiceClip
from app.mqtt.topics import topic_for
from app.schemas.app import (
    AppDeviceOut,
    AppSettingsIn,
    BootstrapOut,
    DeviceOptionOut,
    DrinkDayOut,
    PostureCheckIn,
    PostureDayOut,
    PostureFrameOut,
    PostureRecordOut,
    ReminderSummaryOut,
    SettingsUpdateIn,
    VoiceAddIn,
    VoiceClipOut,
    VoiceLibraryOut,
    VoiceRenameIn,
    VoiceResetIn,
    VoiceSelectIn,
    WaterMeasureIn,
    WaterReadingOut,
    WeightActionIn,
    WeightCalibrateIn,
    WeightCalibrationOut,
)
from app.schemas.auth_app import BindDeviceIn
from app.schemas.provisioning import ClaimCodeOut
from app.schemas.wifi import WifiConfigIn, WifiConfigOut
from app.services.app_service import (
    _clamp_float,
    _clamp_int,
    add_voice,
    attach_posture_image,
    app_device_with_camera,
    build_bootstrap,
    delete_voice,
    rename_voice,
    device_options,
    drink_days,
    get_or_create_settings,
    get_settings_or_default,
    parse_occurred_at,
    posture_frame_file,
    posture_frames,
    posture_kind,
    posture_today,
    record_posture,
    reminder_summary,
    reset_voice,
    select_voice,
    selected_voice_id,
    settings_model,
    store_posture_frame,
    update_settings,
    voice_library,
    water_grade,
    water_readings,
    clip_audio_file,
)
from app.services.binding_service import rotate_bind_code
from app.services.command_service import CommandBroker
from app.services.device_service import is_camera_device, normalize_device_id
from app.services.event_service import add_device_event
from app.services.provisioning_service import request_claim_code, verify_claim_code

router = APIRouter(prefix="/api/v1/app", tags=["app"])


def _offset(value: int | None, settings: Settings) -> int:
    offset = settings.app_timezone_offset_minutes if value is None else value
    return max(-720, min(840, offset))


def _user_name(auth: AppAuthContext) -> str:
    name = (auth.user.display_name or "").strip()
    # 昵称损坏（例如历史数据里的 "??"）时退回邮箱前缀，避免首页显示「晚上好，??」。
    if not name or set(name) <= {"?", "？", " "}:
        email = auth.user.email or ""
        return email.split("@")[0] if email else "朋友"
    return name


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
    if is_camera_device(device):
        raise HTTPException(
            status_code=409, detail="摄像头设备不能绑定账号，请关联到水杯主设备"
        )

    now = utcnow()
    existing = await session.get(UserDevice, (auth.user.id, device.id))
    if existing is not None:
        # Already ours: re-binding is a no-op, no code needed.
        return await app_device_with_camera(session, device, now)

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
    return await app_device_with_camera(session, device, now)


@router.post("/devices/{device_id}/claim-auto", response_model=AppDeviceOut)
async def claim_device_auto(
    request: Request,
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> AppDeviceOut:
    """配网成功后自动绑定设备到当前账号（免认领码）。

    前提：设备已联网激活（activated_at 非空且不是 pending）且没有被任何账号绑定。
    本地/演示环境由 APP_AUTO_BIND_AFTER_PROVISION 开关控制（默认开启）；
    关闭后仍走「邮箱认领码」流程。
    """
    if not auth.settings.app_auto_bind_after_provision:
        raise HTTPException(status_code=403, detail="自动绑定已关闭，请使用邮件认领码")
    normalized = normalize_device_id(device_id)
    device = await session.get(Device, normalized)
    if device is None or device.status in (
        DeviceStatus.DISABLED.value,
        DeviceStatus.RETIRED.value,
    ):
        raise HTTPException(status_code=404, detail="设备不存在")
    if is_camera_device(device):
        raise HTTPException(
            status_code=409, detail="摄像头设备不能绑定账号，请关联到水杯主设备"
        )

    now = utcnow()
    existing = await session.get(UserDevice, (auth.user.id, device.id))
    if existing is not None:
        return await app_device_with_camera(session, device, now)

    owner = await session.scalar(
        select(UserDevice.user_id).where(UserDevice.device_id == device.id)
    )
    if owner is not None:
        raise HTTPException(status_code=409, detail="设备已被其他账号绑定")

    if device.activated_at is None or device.status == DeviceStatus.PENDING.value:
        raise HTTPException(status_code=425, detail="设备还没联网激活，请稍候")

    session.add(UserDevice(user_id=auth.user.id, device_id=device.id, bound_at=now))
    await add_device_event(
        session,
        device.id,
        DeviceEventType.BOUND.value,
        message=f"绑定到账号 {auth.user.email}（配网自动绑定）",
        meta={"user_id": auth.user.id, "auto": True},
    )
    device.status = DeviceStatus.BOUND.value
    if device.claim_required:
        device.bind_code = None
        device.bind_code_set_at = None
    else:
        await rotate_bind_code(session, device)
    await session.commit()
    await _publish_state(request, device.id)
    return await app_device_with_camera(session, device, now)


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
    return await app_device_with_camera(session, device, utcnow())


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
    if getattr(device, "tds_active", True) is False:
        raise HTTPException(
            status_code=409,
            detail="TDS 暂未开启检测：探头不在水里，先放进去再测",
        )
    broker = _broker(request)
    try:
        result = await broker.request(device.id, "measure_water")
    except TimeoutError as exc:
        raise HTTPException(status_code=504, detail="设备没有响应，靠近一点再试") from exc
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=503, detail="MQTT 未连接，稍后再试") from exc
    data = result.get("data") or {}
    if not result.get("ok") or "ppm" not in data:
        error = str(result.get("error") or "")
        if error == "tds_not_in_water":
            raise HTTPException(
                status_code=409,
                detail="TDS 暂未开启检测：探头不在水里，先放进去再测",
            )
        raise HTTPException(
            status_code=502,
            detail=error or "设备测量失败",
        )
    ppm = _clamp_int(data.get("ppm"), 0, 5000)
    return WaterReadingOut(
        time=utcnow(),
        ppm=ppm,
        grade=water_grade(ppm, payload.low, payload.high),  # type: ignore[arg-type]
    )


def _weight_calibration_out(data: dict) -> WeightCalibrationOut:
    raw_scale = data.get("scale")
    raw_offset = data.get("offset")
    return WeightCalibrationOut(
        weight_g=_clamp_int(data.get("weight_g"), 0, 5000),
        scale=float(raw_scale) if isinstance(raw_scale, (int, float)) else None,
        offset=int(raw_offset) if isinstance(raw_offset, (int, float)) else None,
    )


def _weight_command_error(error: str) -> HTTPException:
    detail = {
        "scale_not_ready": "称重传感器未就绪",
        "invalid_known_weight": "砝码重量需在 10–5000 g 之间",
        "scale_invalid_weight": "校准失败：托盘重量异常，请先空杯归零再放砝码",
    }.get(error, error or "称重操作失败")
    return HTTPException(status_code=502, detail=detail)


@router.post("/weight/tare", response_model=WeightCalibrationOut)
async def tare_weight(
    request: Request,
    payload: WeightActionIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> WeightCalibrationOut:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
    if not device.online:
        raise HTTPException(status_code=409, detail="设备离线，称不了")
    broker = _broker(request)
    try:
        result = await broker.request(device.id, "tare_weight")
    except TimeoutError as exc:
        raise HTTPException(status_code=504, detail="设备没有响应，靠近一点再试") from exc
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=503, detail="MQTT 未连接，稍后再试") from exc
    if not result.get("ok"):
        raise _weight_command_error(str(result.get("error") or ""))
    return _weight_calibration_out(result.get("data") or {})


@router.post("/weight/calibrate", response_model=WeightCalibrationOut)
async def calibrate_weight(
    request: Request,
    payload: WeightCalibrateIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> WeightCalibrationOut:
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
    if not device.online:
        raise HTTPException(status_code=409, detail="设备离线，称不了")
    broker = _broker(request)
    try:
        result = await broker.request(
            device.id,
            "calibrate_weight",
            params={"known_g": payload.known_g},
        )
    except TimeoutError as exc:
        raise HTTPException(status_code=504, detail="设备没有响应，靠近一点再试") from exc
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=503, detail="MQTT 未连接，稍后再试") from exc
    if not result.get("ok"):
        raise _weight_command_error(str(result.get("error") or ""))
    return _weight_calibration_out(result.get("data") or {})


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


async def _play_scene_voice(
    request: Request,
    session: AsyncSession,
    device: Device,
    settings: Settings,
    scene: str,
) -> None:
    """立即播报某场景当前选中的语音（抽查到不够直时用；不推进定时提醒冷却/计数）。"""
    mqtt = getattr(request.app.state, "mqtt", None)
    if mqtt is None or not mqtt.is_connected:
        return
    row = await get_or_create_settings(session, device.id, utcnow())
    if settings_model(row).muted:
        return
    voice_id = await selected_voice_id(session, device.id, scene)
    clip = await session.get(VoiceClip, voice_id) if voice_id else None
    audio_url = None
    if clip is not None and clip.audio_path:
        audio_url = (
            f"{settings.public_base_url.rstrip('/')}"
            f"/api/v1/device/voices/{clip.id}.wav"
        )
    await mqtt.publish(
        topic_for(settings, device.id, "reminder/command"),
        {
            "v": 1,
            "type": "reminder",
            # check- 前缀：抽查触发的播报不计入每日提醒上限
            "request_id": f"check-{uuid4()}",
            "scene": scene,
            "voice_id": voice_id,
            "audio_url": audio_url,
            "text": clip.name if clip is not None else None,
            "fallback": "内置提示音",
            "issued_at": utcnow().isoformat(),
        },
    )


@router.post("/posture/check")
async def check_posture(
    request: Request,
    payload: PostureCheckIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
    settings: Settings = Depends(get_settings_dep),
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
    # 抽查（bridge 已触发一轮即时抓拍）复用那一轮的记录（同一时间戳、同一张截图）。
    round_record_id = str(data.get("record_id") or "")
    row = None
    if round_record_id:
        for _ in range(15):
            row = await session.scalar(
                select(PostureRecord).where(
                    PostureRecord.device_id == device.id,
                    PostureRecord.record_id == round_record_id,
                )
            )
            if row is not None:
                break
            await asyncio.sleep(0.1)
        if row is not None and not row.image_path:
            # 记录已入库，等截图挂上（bridge 在回包前上传，通常已就绪）。
            for _ in range(8):
                await asyncio.sleep(0.1)
                await session.refresh(row)
                if row.image_path:
                    break
    if row is not None:
        record = PostureRecordOut(
            time=row.occurred_at,
            result=posture_kind(row.kind, row.score),  # type: ignore[arg-type]
            score=row.score,
            confidence=row.confidence,
            frame_id=row.id if row.image_path else None,
        )
    else:
        record = PostureRecordOut(
            time=now,
            result=kind,  # type: ignore[arg-type]
            score=_clamp_int(data.get("score"), 0, 100),
            confidence=_clamp_float(data.get("confidence"), 0, 1),
        )
        # The MQTT handler already persists the record; this keeps the response
        # consistent even if the result arrived without a waiter.
        created_id = (
            round_record_id
            or str(result.get("request_id") or "")
            or f"posture-{int(now.timestamp())}"
        )
        await record_posture(
            session,
            device_id=device.id,
            record_id=created_id,
            kind=kind,
            score=record.score,
            confidence=record.confidence,
            occurred_at=now,
            received_at=now,
        )
        await session.commit()
        created = await session.scalar(
            select(PostureRecord).where(
                PostureRecord.device_id == device.id,
                PostureRecord.record_id == created_id,
            )
        )
        if created is not None and created.image_path:
            record = PostureRecordOut(
                time=created.occurred_at,
                result=posture_kind(created.kind, created.score),  # type: ignore[arg-type]
                score=created.score,
                confidence=created.confidence,
                frame_id=created.id,
            )
    if record.result == "slouch":
        # 抽查发现坐姿不合格：立刻播报当前选中的坐姿提醒语音。
        await _play_scene_voice(request, session, device, settings, "posture")
    return {"record": record.model_dump(mode="json")}


@router.get("/posture/live")
async def get_posture_live_frame(
    device_id: str,
    debug_camera: bool = False,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
    settings: Settings = Depends(get_settings_dep),
) -> Response:
    from app.services.camera_source import live_frame

    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    camera_id = device.camera_device_id
    if camera_id:
        camera = await session.get(Device, camera_id)
        if camera is None or not is_camera_device(camera):
            raise HTTPException(
                status_code=409, detail="关联的摄像头设备不存在，请在管理后台重新关联"
            )
        if not camera.ip_address:
            raise HTTPException(
                status_code=409, detail="关联的摄像头还没上报局域网 IP，稍后再试"
            )
        return await live_frame(
            device_id, camera.ip_address, settings, debug_camera, source="camera"
        )
    if not device.ip_address:
        raise HTTPException(status_code=409, detail="设备还没上报局域网 IP，稍后再试")
    return await live_frame(device_id, device.ip_address, settings, debug_camera)


@router.post("/posture/snapshot")
async def upload_posture_snapshot(
    device_id: str = Form(...),
    record_id: str = Form(...),
    kind: str = Form(...),
    score: int = Form(0),
    confidence: float = Form(0.0),
    ts: str = Form(""),
    file: UploadFile = File(...),
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> dict:
    """坐姿抓拍上传（本机 bridge 调用）：把识别到人那一轮的截图存下来。"""
    device = await session.get(Device, normalize_device_id(device_id))
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    if kind not in ("upright", "slouch"):
        raise HTTPException(status_code=422, detail="kind 只能是 upright 或 slouch")
    data = await file.read()
    if not data:
        raise HTTPException(status_code=422, detail="图片为空")
    if len(data) > 2 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="图片最大 2MB")
    name = store_posture_frame(settings, data)
    now = utcnow()
    await attach_posture_image(
        session,
        device_id=device.id,
        record_id=(record_id or f"snap-{int(now.timestamp())}")[:64],
        kind=kind,
        score=max(0, min(100, int(score))),
        confidence=max(0.0, min(1.0, float(confidence))),
        occurred_at=parse_occurred_at(ts, now),
        image_name=name,
    )
    await session.commit()
    return {"ok": True}


@router.get("/posture/frames", response_model=list[PostureFrameOut])
async def list_posture_frames(
    device_id: str,
    limit: int = Query(10, ge=1, le=20),
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> list[PostureFrameOut]:
    """最近识别到人时的画面（最多 10 张，新的在前）。"""
    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    rows = await posture_frames(session, device.id, limit)
    return [
        PostureFrameOut(
            id=row.id,
            time=row.occurred_at,
            result=posture_kind(row.kind, row.score),  # type: ignore[arg-type]
            score=row.score,
            confidence=row.confidence,
        )
        for row in rows
    ]


@router.get("/posture/frames/{frame_id}/image")
async def get_posture_frame_image(
    frame_id: int,
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
    settings: Settings = Depends(get_settings_dep),
):
    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    row = await session.get(PostureRecord, frame_id)
    if row is None or row.device_id != device.id:
        raise HTTPException(status_code=404, detail="画面不存在")
    path = posture_frame_file(settings, row)
    if path is None:
        raise HTTPException(status_code=404, detail="画面不存在")
    return FileResponse(path, media_type="image/jpeg")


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


@router.post("/voices/upload", response_model=VoiceClipOut)
async def upload_voice(
    request: Request,
    device_id: str = Form(...),
    scene: str = Form(...),
    clip_name: str = Form(""),
    duration_seconds: float = Form(0.0),
    source: str = Form("recording"),
    file: UploadFile = File(...),
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> VoiceClipOut:
    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    if scene not in ("drink", "posture"):
        raise HTTPException(status_code=422, detail="scene 只能是 drink 或 posture")
    data = await file.read()
    if not data:
        raise HTTPException(status_code=422, detail="音频为空")
    if len(data) > 2 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="音频最大 2MB")
    duration = duration_seconds
    if duration <= 0:
        try:
            with wave.open(BytesIO(data), "rb") as wf:
                duration = wf.getnframes() / float(wf.getframerate() or 16000)
        except Exception:  # noqa: BLE001
            duration = 1.0
    payload = VoiceAddIn(
        device_id=device.id,
        scene=scene,
        source=source if source in ("recording", "upload") else "recording",
        clip_name=clip_name,
        duration_seconds=max(0.1, min(120.0, duration)),
    )
    clip = await add_voice(session, device.id, payload, audio=data)
    await session.commit()
    await _publish_settings(request, session, device.id, auth.settings)
    await session.commit()
    return clip


@router.get("/voices/{clip_id}/audio")
async def get_voice_audio(
    clip_id: str,
    device_id: str,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
    settings: Settings = Depends(get_settings_dep),
):
    device, _ = await device_owned_or_404(session, auth.user.id, device_id)
    clip = await session.get(VoiceClip, clip_id)
    if clip is None or clip.device_id != device.id:
        raise HTTPException(status_code=404, detail="语音不存在")
    path = clip_audio_file(settings, clip)
    if path is None:
        raise HTTPException(status_code=404, detail="该语音没有音频文件")
    return FileResponse(path, media_type="audio/wav", filename=f"{clip.id}.wav")


@router.patch("/voices/{clip_id}", response_model=VoiceClipOut)
async def rename_voice_endpoint(
    clip_id: str,
    payload: VoiceRenameIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> VoiceClipOut:
    """给语音改显示名（录音/自定义语音）。"""
    device, _ = await device_owned_or_404(session, auth.user.id, payload.device_id)
    clip = await rename_voice(session, device.id, clip_id, payload.name)
    await session.commit()
    return clip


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

@router.get("/wifi/networks")
async def wifi_networks() -> dict:
    """本机 WiFi 扫描（后端代扫，供 App 配网页展示候选热点）。

    App 以普通权限运行时，Windows 会拒绝它调用 netsh 读取 WLAN 信息，
    因此由后端执行扫描并返回结果。本接口仅本机开发使用，无需鉴权。
    """
    from app.services.wifi_scan import scan_wifi_async

    return await scan_wifi_async()


@router.get("/wifi/saved", response_model=list[WifiConfigOut])
async def list_saved_wifi(
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> list[WifiConfigOut]:
    """Return this account's saved Wi-Fi credentials (owner-only)."""
    rows = (
        await session.execute(
            select(UserWifiConfig)
            .where(UserWifiConfig.user_id == auth.user.id)
            .order_by(UserWifiConfig.updated_at.desc())
        )
    ).scalars().all()
    out: list[WifiConfigOut] = []
    for row in rows:
        try:
            password = decrypt_wifi_password(
                row.password_encrypted, auth.settings.credential_secret
            )
        except (ValueError, TypeError):
            # A corrupt/legacy row or rotated secret should not break the list;
            # the user can overwrite it by provisioning again.
            password = ""
        out.append(
            WifiConfigOut(ssid=row.ssid, password=password, updated_at=row.updated_at)
        )
    return out


@router.put("/wifi/saved", response_model=WifiConfigOut)
async def save_wifi(
    payload: WifiConfigIn,
    session: AsyncSession = Depends(get_session),
    auth: AppAuthContext = Depends(require_app_user),
) -> WifiConfigOut:
    """Upsert one Wi-Fi credential under the signed-in account.

    Passwords are encrypted before they touch the database. The App calls this
    after a successful BLE provisioning write so the account has a reusable,
    encrypted copy for the next Wi-Fi change; device-specific state (SSID,
    model, firmware) remains in the devices table.
    """
    ssid = payload.ssid.strip()
    if not ssid:
        raise HTTPException(status_code=422, detail="WiFi 名称不能为空")
    row = await session.scalar(
        select(UserWifiConfig).where(
            UserWifiConfig.user_id == auth.user.id,
            UserWifiConfig.ssid == ssid,
        )
    )
    encrypted = encrypt_wifi_password(payload.password, auth.settings.credential_secret)
    if row is None:
        row = UserWifiConfig(
            user_id=auth.user.id,
            ssid=ssid,
            password_encrypted=encrypted,
        )
        session.add(row)
    else:
        row.password_encrypted = encrypted
        row.updated_at = utcnow()
    await session.commit()
    await session.refresh(row)
    return WifiConfigOut(ssid=row.ssid, password=payload.password, updated_at=row.updated_at)
