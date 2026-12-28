from __future__ import annotations

import math
from datetime import UTC, date, datetime, timedelta
from typing import Any

from fastapi import HTTPException
from pydantic import ValidationError
from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

import hashlib
from pathlib import Path

from app.core.config import Settings, get_settings
from app.core.constants import CAMERA_MODELS
from app.core.time import utcnow
from app.db.models import (
    Device,
    DeviceSettings,
    DrinkEvent,
    PostureRecord,
    ReminderEvent,
    UserDevice,
    VoiceClip,
    VoiceSelection,
    WaterReading,
    new_id,
)
from app.schemas.app import (
    AppCameraOut,
    AppDeviceOut,
    AppSettingsIn,
    AppStateOut,
    BootstrapOut,
    DeviceOptionOut,
    DrinkDayOut,
    DrinkEventOut,
    PostureDayOut,
    PostureRecordOut,
    ReminderSummaryOut,
    UserOut,
    VoiceAddIn,
    VoiceClipOut,
    VoiceLibraryOut,
    WaterReadingOut,
)

SCENES = ("drink", "posture")
SCENE_LABELS = {"drink": "喝水", "posture": "坐姿"}

BUILTIN_VOICES: dict[str, list[dict[str, Any]]] = {
    "drink": [
        {
            "name": "默认·喝水喝水 1",
            "source": "builtin",
            "duration_seconds": 1.87,
            "subtitle": "内置",
            "builtin": True,
            "preset": "drink.wav",
        },
        {
            "name": "默认·喝水喝水 2",
            "source": "builtin",
            "duration_seconds": 1.87,
            "subtitle": "内置",
            "builtin": True,
            "preset": "drink.wav",
        },
        {
            "name": "默认·喝水喝水 3",
            "source": "builtin",
            "duration_seconds": 1.87,
            "subtitle": "内置",
            "builtin": True,
            "preset": "drink.wav",
        },
    ],
    "posture": [
        {
            "name": "默认·坐姿良好 1",
            "source": "builtin",
            "duration_seconds": 2.58,
            "subtitle": "内置",
            "builtin": True,
            "preset": "posture.wav",
        },
        {
            "name": "默认·坐姿良好 2",
            "source": "builtin",
            "duration_seconds": 2.58,
            "subtitle": "内置",
            "builtin": True,
            "preset": "posture.wav",
        },
        {
            "name": "默认·坐姿良好 3",
            "source": "builtin",
            "duration_seconds": 2.58,
            "subtitle": "内置",
            "builtin": True,
            "preset": "posture.wav",
        },
    ],
}

# 出厂预设 WAV（随仓库一起分发，seed 时复制到 voice_audio_dir）
PRESET_VOICE_DIR = Path(__file__).resolve().parents[1] / "assets" / "voices"
_PRESET_DURATION = {"drink.wav": 1.87, "posture.wav": 2.58}


def default_settings_dict() -> dict[str, Any]:
    return AppSettingsIn().model_dump()


def _clamp_int(value: Any, minimum: int | None = None, maximum: int | None = None) -> int:
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        parsed = 0
    if minimum is not None:
        parsed = max(minimum, parsed)
    if maximum is not None:
        parsed = min(maximum, parsed)
    return parsed


def _clamp_float(value: Any, minimum: float | None = None, maximum: float | None = None) -> float:
    try:
        parsed = float(value)
    except (TypeError, ValueError):
        parsed = 0.0
    if not math.isfinite(parsed):
        parsed = 0.0
    if minimum is not None:
        parsed = max(minimum, parsed)
    if maximum is not None:
        parsed = min(maximum, parsed)
    return parsed


def parse_occurred_at(raw: str | None, fallback: datetime) -> datetime:
    if not raw:
        return fallback
    try:
        parsed = datetime.fromisoformat(str(raw))
    except ValueError:
        return fallback
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=UTC)
    parsed = parsed.astimezone(UTC)
    if parsed > fallback + timedelta(minutes=5):
        return fallback
    return parsed


def local_now(now: datetime, offset_minutes: int) -> datetime:
    return now.astimezone(UTC) + timedelta(minutes=offset_minutes)


def local_date_str(now: datetime, offset_minutes: int) -> str:
    return local_now(now, offset_minutes).date().isoformat()


def day_bounds_utc(day: date, offset_minutes: int) -> tuple[datetime, datetime]:
    start_local = datetime(day.year, day.month, day.day, tzinfo=UTC)
    start_utc = start_local - timedelta(minutes=offset_minutes)
    return start_utc, start_utc + timedelta(days=1)


def today_bounds_utc(now: datetime, offset_minutes: int) -> tuple[datetime, datetime]:
    return day_bounds_utc(local_now(now, offset_minutes).date(), offset_minutes)


def relative_label(value: datetime | None, now: datetime) -> str:
    if value is None:
        return "还没心跳"
    seconds = max(0, int((now - value).total_seconds()))
    if seconds < 5:
        return "刚刚"
    if seconds < 60:
        return f"{seconds} 秒前"
    minutes = seconds // 60
    if minutes < 60:
        return f"{minutes} 分钟前"
    hours = minutes // 60
    if hours < 24:
        return f"{hours} 小时前"
    return f"{hours // 24} 天前"


def signal_label(rssi: int | None) -> str:
    if rssi is None:
        return "—"
    if rssi >= -60:
        return "强"
    if rssi >= -75:
        return "中"
    return "弱"


def app_camera(camera: Device) -> AppCameraOut:
    return AppCameraOut(
        id=camera.id,
        name=camera.name,
        model=camera.hardware_model or camera.model,
        online=camera.online,
        fw_version=camera.fw_version,
        ip_address=camera.ip_address,
        last_seen_at=camera.last_seen_at,
    )


async def camera_for_device(session: AsyncSession, device: Device) -> Device | None:
    """返回主设备关联的 camera-v1 设备；未关联/不存在/型号不符时为 None。"""
    if not device.camera_device_id:
        return None
    camera = await session.get(Device, device.camera_device_id)
    if camera is None or (camera.hardware_model or camera.model) not in CAMERA_MODELS:
        return None
    return camera


def app_device(
    device: Device, now: datetime, camera: Device | None = None
) -> AppDeviceOut:
    return AppDeviceOut(
        id=device.id,
        name=device.name,
        model=device.hardware_model or device.model,
        online=device.online,
        weight_g=device.weight_g or 0,
        calibration_error_g=device.calibration_error_g,
        signal=signal_label(device.rssi_dbm),
        last_heartbeat_label=relative_label(device.last_heartbeat_at or device.last_seen_at, now),
        ssid=device.ssid or "",
        water_temp_c=device.water_temp_c,
        tds_ppm=device.tds_ppm,
        tds_active=bool(getattr(device, "tds_active", True)),
        tds_last_ppm=getattr(device, "tds_last_ppm", None),
        tds_last_at=getattr(device, "tds_last_at", None),
        turbidity_ntu=device.turbidity_ntu,
        battery_pct=device.battery_pct,
        distance_cm=device.distance_cm,
        fw_version=device.fw_version,
        last_seen_at=device.last_seen_at,
        camera=app_camera(camera) if camera is not None else None,
    )


async def app_device_with_camera(
    session: AsyncSession, device: Device, now: datetime
) -> AppDeviceOut:
    return app_device(device, now, await camera_for_device(session, device))


def water_grade(ppm: int, low: int = 300, high: int = 500) -> str:
    if ppm < low:
        return "good"
    if ppm <= high:
        return "medium"
    return "bad"


def _water_out(row: WaterReading, low: int, high: int) -> WaterReadingOut:
    return WaterReadingOut(
        time=row.occurred_at,
        ppm=row.ppm,
        grade=water_grade(row.ppm, low, high),  # type: ignore[arg-type]
    )


async def get_or_create_settings(
    session: AsyncSession,
    device_id: str,
    now: datetime | None = None,
) -> DeviceSettings:
    row = await session.get(DeviceSettings, device_id)
    if row is not None:
        return row
    current = now or utcnow()
    row = DeviceSettings(
        device_id=device_id,
        settings=default_settings_dict(),
        last_drink_at=current,
        last_posture_at=current,
        created_at=current,
        updated_at=current,
    )
    session.add(row)
    await session.flush()
    return row


async def get_settings_or_default(
    session: AsyncSession,
    device_id: str,
    now: datetime | None = None,
) -> DeviceSettings:
    """Return stored settings without creating a row for unbound devices."""
    row = await session.get(DeviceSettings, device_id)
    if row is not None:
        return row
    current = now or utcnow()
    return DeviceSettings(
        device_id=device_id,
        settings=default_settings_dict(),
        last_drink_at=None,
        last_posture_at=None,
        created_at=current,
        updated_at=current,
    )


def settings_model(row: DeviceSettings) -> AppSettingsIn:
    try:
        return AppSettingsIn.model_validate(row.settings or {})
    except ValidationError:
        return AppSettingsIn()


async def update_settings(
    session: AsyncSession,
    device_id: str,
    payload: AppSettingsIn,
    now: datetime | None = None,
) -> DeviceSettings:
    row = await get_or_create_settings(session, device_id, now)
    row.settings = payload.model_dump()
    row.updated_at = now or utcnow()
    await session.flush()
    return row


LEGACY_DEMO_VOICES = ("录音 12-03 14:20", "你昨天让我温柔点")


def preset_voice_path(name: str) -> Path:
    return PRESET_VOICE_DIR / name


def store_clip_audio(settings: Settings, clip_id: str, data: bytes) -> tuple[str, str, int]:
    """Write a WAV for a clip; returns (relative path, sha256, size)."""
    target_dir = Path(settings.voice_audio_dir)
    target_dir.mkdir(parents=True, exist_ok=True)
    filename = f"{clip_id}.wav"
    (target_dir / filename).write_bytes(data)
    return filename, hashlib.sha256(data).hexdigest(), len(data)


def clip_audio_file(settings: Settings, clip: VoiceClip) -> Path | None:
    if not clip.audio_path:
        return None
    path = Path(settings.voice_audio_dir) / clip.audio_path
    return path if path.exists() else None


async def _attach_builtin_audio(
    session: AsyncSession, device_id: str, settings: Settings
) -> None:
    """Every builtin clip gets a private copy of its preset WAV (idempotent)."""
    rows = list(
        (
            await session.execute(
                select(VoiceClip).where(
                    VoiceClip.device_id == device_id,
                    VoiceClip.builtin.is_(True),
                )
            )
        ).scalars()
    )
    changed = False
    for row in rows:
        if row.audio_path:
            continue
        preset = next(
            (
                item["preset"]
                for item in BUILTIN_VOICES.get(row.scene, [])
                if item["name"] == row.name
            ),
            "drink.wav" if row.scene == "drink" else "posture.wav",
        )
        src = preset_voice_path(preset)
        if not src.exists():
            continue
        rel, digest, size = store_clip_audio(settings, row.id, src.read_bytes())
        row.audio_path, row.audio_sha256, row.audio_bytes = rel, digest, size
        row.duration_seconds = _PRESET_DURATION.get(preset, row.duration_seconds)
        changed = True
    if changed:
        await session.flush()


async def ensure_voice_seed(
    session: AsyncSession,
    device_id: str,
    settings: Settings | None = None,
) -> None:
    settings = settings or get_settings()
    # 清理早期版本预置在产品库里的示例录音/示例文字语音。
    legacy_ids = list(
        (
            await session.execute(
                select(VoiceClip.id).where(
                    VoiceClip.device_id == device_id,
                    VoiceClip.builtin.is_(False),
                    VoiceClip.name.in_(LEGACY_DEMO_VOICES),
                )
            )
        ).scalars()
    )
    if legacy_ids:
        await session.execute(
            delete(VoiceSelection).where(
                VoiceSelection.device_id == device_id,
                VoiceSelection.clip_id.in_(legacy_ids),
            )
        )
        await session.execute(
            delete(VoiceClip).where(VoiceClip.id.in_(legacy_ids))
        )
        await session.flush()

    count = await session.scalar(
        select(func.count(VoiceClip.id)).where(VoiceClip.device_id == device_id)
    )
    if not count:
        for scene, clips in BUILTIN_VOICES.items():
            for item in clips:
                session.add(
                    VoiceClip(
                        device_id=device_id,
                        scene=scene,
                        name=item["name"],
                        source=item["source"],
                        duration_seconds=item["duration_seconds"],
                        subtitle=item.get("subtitle"),
                        builtin=bool(item.get("builtin")),
                    )
                )
        await session.flush()

    await _attach_builtin_audio(session, device_id, settings)

    selected = {
        row.scene: row.clip_id
        for row in (
            await session.execute(
                select(VoiceSelection).where(VoiceSelection.device_id == device_id)
            )
        ).scalars()
    }
    for scene in SCENES:
        if scene in selected:
            continue
        first = await session.scalar(
            select(VoiceClip.id)
            .where(
                VoiceClip.device_id == device_id,
                VoiceClip.scene == scene,
                VoiceClip.builtin.is_(True),
            )
            .order_by(VoiceClip.created_at.asc())
            .limit(1)
        )
        if first:
            session.add(
                VoiceSelection(device_id=device_id, scene=scene, clip_id=first)
            )
    await session.flush()



async def voice_library(session: AsyncSession, device_id: str) -> VoiceLibraryOut:
    await ensure_voice_seed(session, device_id)
    rows = list(
        (
            await session.execute(
                select(VoiceClip)
                .where(VoiceClip.device_id == device_id)
                .order_by(VoiceClip.created_at.asc())
            )
        ).scalars()
    )
    clips: dict[str, list[VoiceClipOut]] = {scene: [] for scene in SCENES}
    for row in rows:
        if row.scene in clips:
            clips[row.scene].append(
                VoiceClipOut(
                    id=row.id,
                    name=row.name,
                    source=row.source,
                    duration_seconds=row.duration_seconds,
                    subtitle=row.subtitle,
                    created_at=row.created_at,
                    has_audio=bool(row.audio_path),
                )
            )
    selections = {
        row.scene: row.clip_id
        for row in (
            await session.execute(
                select(VoiceSelection).where(VoiceSelection.device_id == device_id)
            )
        ).scalars()
    }
    current_ids: dict[str, str] = {}
    for scene in SCENES:
        clip_id = selections.get(scene)
        if clip_id is None or not any(item.id == clip_id for item in clips[scene]):
            clip_id = next(
                (item.id for item in clips[scene] if item.source == "builtin"),
                clips[scene][0].id if clips[scene] else "",
            )
        if clip_id:
            current_ids[scene] = clip_id
    return VoiceLibraryOut(clips=clips, current_ids=current_ids)


async def selected_voice_id(
    session: AsyncSession,
    device_id: str,
    scene: str,
) -> str | None:
    await ensure_voice_seed(session, device_id)
    row = await session.get(VoiceSelection, (device_id, scene))
    if row is not None:
        return row.clip_id
    fallback = (
        await session.execute(
            select(VoiceClip)
            .where(
                VoiceClip.device_id == device_id,
                VoiceClip.scene == scene,
                VoiceClip.builtin.is_(True),
            )
            .order_by(VoiceClip.created_at.asc())
        )
    ).scalars().first()
    return fallback.id if fallback is not None else None


async def add_voice(
    session: AsyncSession,
    device_id: str,
    payload: VoiceAddIn,
    now: datetime | None = None,
    *,
    audio: bytes | None = None,
    settings: Settings | None = None,
) -> VoiceClipOut:
    settings = settings or get_settings()
    await ensure_voice_seed(session, device_id, settings)
    count = (
        await session.scalar(
            select(func.count(VoiceClip.id)).where(
                VoiceClip.device_id == device_id,
                VoiceClip.scene == payload.scene,
            )
        )
        or 0
    )
    if count >= 5:
        raise HTTPException(status_code=409, detail="每个场景最多 5 条语音，先删一条")

    current = now or utcnow()
    if payload.clip_name:
        name = payload.clip_name
    elif payload.source == "text" and payload.text:
        name = payload.text[:10] + ("…" if len(payload.text) > 10 else "")
    elif payload.source == "recording":
        name = f"录音 {current.month:02d}-{current.day:02d} {current.hour:02d}:{current.minute:02d}"
    elif payload.source == "upload":
        name = "上传音频"
    else:
        name = "新语音"

    clip = VoiceClip(
        device_id=device_id,
        scene=payload.scene,
        name=name or "新语音",
        source=payload.source,
        duration_seconds=payload.duration_seconds,
        subtitle=payload.source,
        text=payload.text or None,
        builtin=False,
        created_at=current,
    )
    session.add(clip)
    await session.flush()

    if audio:
        rel, digest, size = store_clip_audio(settings, clip.id, audio)
        clip.audio_path, clip.audio_sha256, clip.audio_bytes = rel, digest, size

    await _set_selection(session, device_id, payload.scene, clip.id)
    return VoiceClipOut(
        id=clip.id,
        name=clip.name,
        source=clip.source,
        duration_seconds=clip.duration_seconds,
        subtitle=clip.subtitle,
        created_at=clip.created_at,
        has_audio=bool(clip.audio_path),
    )



async def _set_selection(session: AsyncSession, device_id: str, scene: str, clip_id: str) -> None:
    row = await session.get(VoiceSelection, (device_id, scene))
    if row is None:
        session.add(VoiceSelection(device_id=device_id, scene=scene, clip_id=clip_id))
    else:
        row.clip_id = clip_id
    await session.flush()


async def select_voice(session: AsyncSession, device_id: str, scene: str, clip_id: str) -> None:
    clip = await session.get(VoiceClip, clip_id)
    if clip is None or clip.device_id != device_id or clip.scene != scene:
        raise HTTPException(status_code=404, detail="语音不存在")
    await _set_selection(session, device_id, scene, clip_id)


async def reset_voice(session: AsyncSession, device_id: str, scene: str) -> None:
    await ensure_voice_seed(session, device_id)
    row = (
        await session.execute(
            select(VoiceClip)
            .where(
                VoiceClip.device_id == device_id,
                VoiceClip.scene == scene,
                VoiceClip.builtin.is_(True),
            )
            .order_by(VoiceClip.created_at.asc())
        )
    ).scalars().first()
    if row is None:
        raise HTTPException(status_code=404, detail="没有可用的内置语音")
    await _set_selection(session, device_id, scene, row.id)


async def rename_voice(
    session: AsyncSession,
    device_id: str,
    clip_id: str,
    name: str,
) -> VoiceClipOut:
    """给语音改名（录音/自定义语音）。内置语音也可以改显示名。"""
    clip = await session.get(VoiceClip, clip_id)
    if clip is None or clip.device_id != device_id:
        raise HTTPException(status_code=404, detail="语音不存在")
    clean = (name or "").strip()
    if not clean:
        raise HTTPException(status_code=422, detail="名称不能为空")
    if len(clean) > 20:
        raise HTTPException(status_code=422, detail="名称最多 20 个字")
    clip.name = clean
    await session.flush()
    return VoiceClipOut(
        id=clip.id,
        name=clip.name,
        source=clip.source,
        duration_seconds=clip.duration_seconds,
        subtitle=clip.subtitle,
        created_at=clip.created_at,
        has_audio=bool(clip.audio_path),
    )


async def delete_voice(session: AsyncSession, device_id: str, clip_id: str) -> None:
    clip = await session.get(VoiceClip, clip_id)
    if clip is None or clip.device_id != device_id:
        raise HTTPException(status_code=404, detail="语音不存在")
    if clip.builtin:
        raise HTTPException(status_code=400, detail="内置语音不能删除")
    scene = clip.scene
    await session.delete(clip)
    await session.flush()
    selection = await session.get(VoiceSelection, (device_id, scene))
    if selection is not None and selection.clip_id == clip_id:
        fallback = (
            await session.execute(
                select(VoiceClip)
                .where(
                    VoiceClip.device_id == device_id,
                    VoiceClip.scene == scene,
                    VoiceClip.builtin.is_(True),
                )
                .order_by(VoiceClip.created_at.asc())
            )
        ).scalars().first()
        if fallback is not None:
            selection.clip_id = fallback.id
    await session.flush()


async def record_drink(
    session: AsyncSession,
    device_id: str,
    event_id: str,
    kind: str,
    amount_ml: int,
    away_minutes: int,
    occurred_at: datetime,
    received_at: datetime,
) -> bool:
    exists = await session.scalar(
        select(DrinkEvent.id).where(
            DrinkEvent.device_id == device_id,
            DrinkEvent.event_id == event_id,
        )
    )
    if exists is not None:
        return False
    session.add(
        DrinkEvent(
            device_id=device_id,
            event_id=event_id,
            kind=kind,
            amount_ml=amount_ml,
            away_minutes=away_minutes,
            occurred_at=occurred_at,
            received_at=received_at,
        )
    )
    return True


def store_posture_frame(settings: Settings, data: bytes) -> str:
    """Save a posture snapshot JPEG; returns the stored filename."""
    target_dir = Path(settings.posture_frame_dir)
    target_dir.mkdir(parents=True, exist_ok=True)
    filename = f"{new_id()}.jpg"
    (target_dir / filename).write_bytes(data)
    return filename


def posture_frame_file(settings: Settings, row: PostureRecord) -> Path | None:
    if not row.image_path:
        return None
    path = Path(settings.posture_frame_dir) / Path(row.image_path).name
    return path if path.exists() else None


async def attach_posture_image(
    session: AsyncSession,
    device_id: str,
    record_id: str,
    kind: str,
    score: int,
    confidence: float,
    occurred_at: datetime,
    image_name: str,
) -> None:
    """Attach a snapshot to a posture record (upsert; race with the MQTT handler)."""
    from sqlalchemy.dialects.sqlite import insert as sqlite_insert

    kind = posture_kind(kind, score)
    stmt = (
        sqlite_insert(PostureRecord)
        .values(
            device_id=device_id,
            record_id=record_id,
            kind=kind,
            score=score,
            confidence=confidence,
            occurred_at=occurred_at,
            received_at=utcnow(),
            image_path=image_name,
        )
        .on_conflict_do_update(
            index_elements=["device_id", "record_id"],
            set_={"image_path": image_name},
        )
    )
    await session.execute(stmt)
    await session.flush()


async def posture_frames(
    session: AsyncSession, device_id: str, limit: int = 10
) -> list[PostureRecord]:
    """Latest posture records that have a snapshot, newest first."""
    rows = await session.execute(
        select(PostureRecord)
        .where(
            PostureRecord.device_id == device_id,
            PostureRecord.image_path.is_not(None),
        )
        .order_by(PostureRecord.occurred_at.desc())
        .limit(max(1, min(limit, 20)))
    )
    return list(rows.scalars())


POSTURE_UPRIGHT_MIN_SCORE = 80


def posture_kind(kind: str, score: int) -> str:
    """坐姿结果归一化：80 分以下一律记为「不够直」(slouch)。"""
    if str(kind) == "upright" and int(score) < POSTURE_UPRIGHT_MIN_SCORE:
        return "slouch"
    return str(kind)


async def record_posture(
    session: AsyncSession,
    device_id: str,
    record_id: str,
    kind: str,
    score: int,
    confidence: float,
    occurred_at: datetime,
    received_at: datetime,
) -> bool:
    exists = await session.scalar(
        select(PostureRecord.id).where(
            PostureRecord.device_id == device_id,
            PostureRecord.record_id == record_id,
        )
    )
    if exists is not None:
        return False
    session.add(
        PostureRecord(
            device_id=device_id,
            record_id=record_id,
            kind=posture_kind(kind, score),
            score=score,
            confidence=confidence,
            occurred_at=occurred_at,
            received_at=received_at,
        )
    )
    return True


async def record_water(
    session: AsyncSession,
    device_id: str,
    ppm: int,
    water_temp_c: float | None,
    turbidity_ntu: float | None,
    occurred_at: datetime,
    received_at: datetime,
    measurement_id: str | None = None,
    source: str = "measure",
) -> bool:
    if measurement_id:
        exists = await session.scalar(
            select(WaterReading.id).where(
                WaterReading.device_id == device_id,
                WaterReading.measurement_id == measurement_id,
            )
        )
        if exists is not None:
            return False
    session.add(
        WaterReading(
            device_id=device_id,
            measurement_id=measurement_id,
            ppm=ppm,
            water_temp_c=water_temp_c,
            turbidity_ntu=turbidity_ntu,
            occurred_at=occurred_at,
            received_at=received_at,
            source=source,
        )
    )
    return True


async def sample_heartbeat_water(
    session: AsyncSession,
    device: Device,
    now: datetime,
    sample_seconds: int = 300,
    delta_ppm: int = 10,
) -> bool:
    if device.tds_ppm is None:
        return False
    if getattr(device, "tds_active", True) is False:
        # TDS 探头不在水里：暂停记录，保留最近一次有效数据。
        return False
    last = (
        await session.execute(
            select(WaterReading)
            .where(WaterReading.device_id == device.id)
            .order_by(WaterReading.occurred_at.desc())
            .limit(1)
        )
    ).scalars().first()
    if last is not None:
        age = (now - last.occurred_at).total_seconds()
        if age < sample_seconds and abs(last.ppm - device.tds_ppm) < delta_ppm:
            return False
    return await record_water(
        session,
        device_id=device.id,
        ppm=device.tds_ppm,
        water_temp_c=device.water_temp_c,
        turbidity_ntu=device.turbidity_ntu,
        occurred_at=now,
        received_at=now,
        source="heartbeat",
    )


async def record_reminder_ack(
    session: AsyncSession,
    device_id: str,
    scene: str,
    action: str,
    request_id: str | None,
    event_id: str | None,
    voice_id: str | None,
    reason: str | None,
    occurred_at: datetime,
    received_at: datetime,
) -> bool:
    row = None
    if request_id:
        row = (
            await session.execute(
                select(ReminderEvent)
                .where(
                    ReminderEvent.device_id == device_id,
                    ReminderEvent.request_id == request_id,
                )
                .order_by(ReminderEvent.id.desc())
                .limit(1)
            )
        ).scalars().first()
    if row is not None:
        row.action = action
        row.voice_id = voice_id or row.voice_id
        row.reason = reason
        row.occurred_at = occurred_at
        row.received_at = received_at
        return False
    if event_id:
        exists = await session.scalar(
            select(ReminderEvent.id).where(
                ReminderEvent.device_id == device_id,
                ReminderEvent.event_id == event_id,
            )
        )
        if exists is not None:
            return False
    session.add(
        ReminderEvent(
            device_id=device_id,
            event_id=event_id,
            request_id=request_id,
            scene=scene,
            action=action,
            voice_id=voice_id,
            reason=reason,
            occurred_at=occurred_at,
            received_at=received_at,
        )
    )
    return True


async def record_reminder_sent(
    session: AsyncSession,
    device_id: str,
    scene: str,
    request_id: str,
    voice_id: str | None,
    now: datetime,
) -> ReminderEvent:
    event = ReminderEvent(
        device_id=device_id,
        event_id=None,
        request_id=request_id,
        scene=scene,
        action="sent",
        voice_id=voice_id,
        occurred_at=now,
        received_at=now,
    )
    session.add(event)
    await session.flush()
    return event


async def update_device_water(
    session: AsyncSession,
    device: Device,
    ppm: int,
    water_temp_c: float | None,
    turbidity_ntu: float | None,
) -> None:
    device.tds_ppm = ppm
    if water_temp_c is not None:
        device.water_temp_c = water_temp_c
    if turbidity_ntu is not None:
        device.turbidity_ntu = turbidity_ntu
    device.updated_at = utcnow()


async def drink_days(
    session: AsyncSession,
    device_id: str,
    count: int,
    offset_minutes: int,
    goal: int,
    now: datetime | None = None,
    history_since: datetime | None = None,
) -> list[DrinkDayOut]:
    current = now or utcnow()
    today = local_now(current, offset_minutes).date()
    first = today - timedelta(days=max(0, count - 1))
    start, _ = day_bounds_utc(first, offset_minutes)
    _, end = day_bounds_utc(today, offset_minutes)
    if history_since is not None:
        start = max(start, history_since)
    rows = list(
        (
            await session.execute(
                select(DrinkEvent)
                .where(
                    DrinkEvent.device_id == device_id,
                    DrinkEvent.occurred_at >= start,
                    DrinkEvent.occurred_at < end,
                )
                .order_by(DrinkEvent.occurred_at.asc())
            )
        ).scalars()
    )
    grouped: dict[str, list[DrinkEventOut]] = {}
    for row in rows:
        key = local_now(row.occurred_at, offset_minutes).date().isoformat()
        grouped.setdefault(key, []).append(
            DrinkEventOut(
                time=row.occurred_at,
                type=row.kind,  # type: ignore[arg-type]
                amount_ml=row.amount_ml,
                away_minutes=row.away_minutes,
            )
        )
    days: list[DrinkDayOut] = []
    for index in range(count):
        day = first + timedelta(days=index)
        key = day.isoformat()
        days.append(
            DrinkDayOut(date=key, goal_at_day=goal, events=grouped.get(key, []))
        )
    return days


async def posture_today(
    session: AsyncSession,
    device_id: str,
    offset_minutes: int,
    now: datetime | None = None,
    history_since: datetime | None = None,
) -> PostureDayOut:
    current = now or utcnow()
    start, end = today_bounds_utc(current, offset_minutes)
    if history_since is not None and history_since > start:
        start = history_since
    rows = list(
        (
            await session.execute(
                select(PostureRecord)
                .where(
                    PostureRecord.device_id == device_id,
                    PostureRecord.occurred_at >= start,
                    PostureRecord.occurred_at < end,
                )
                .order_by(PostureRecord.occurred_at.asc())
            )
        ).scalars()
    )
    return PostureDayOut(
        date=local_date_str(current, offset_minutes),
        records=[
            PostureRecordOut(
                time=row.occurred_at,
                result=posture_kind(row.kind, row.score),  # type: ignore[arg-type]
                score=row.score,
                confidence=row.confidence,
                frame_id=row.id if row.image_path else None,
            )
            for row in rows
        ],
    )


async def water_readings(
    session: AsyncSession,
    device_id: str,
    limit: int,
    low: int,
    high: int,
    history_since: datetime | None = None,
) -> list[WaterReadingOut]:
    conditions = [WaterReading.device_id == device_id]
    if history_since is not None:
        conditions.append(WaterReading.occurred_at >= history_since)
    rows = list(
        (
            await session.execute(
                select(WaterReading)
                .where(*conditions)
                .order_by(WaterReading.occurred_at.desc())
                .limit(limit)
            )
        ).scalars()
    )
    return [_water_out(row, low, high) for row in rows]


def _local_minute(value: datetime, offset_minutes: int) -> int:
    local = local_now(value, offset_minutes)
    return local.hour * 60 + local.minute


def _in_windows(minute: int, windows: list[Any]) -> bool:
    return any(item.start <= minute < item.end for item in windows)


def _in_dnd(minute: int, dnd: Any) -> bool:
    return dnd is not None and dnd.start <= minute < dnd.end


def _next_window_start(minute: int, windows: list[Any]) -> int | None:
    if not windows:
        return None
    starts = sorted(item.start for item in windows)
    for start in starts:
        if start > minute:
            return start
    return starts[0]


def _label_for_minute(minute: int, offset_minutes: int, now: datetime) -> str:
    local = local_now(now, offset_minutes)
    target = local.replace(hour=minute // 60, minute=minute % 60, second=0, microsecond=0)
    if target <= local:
        target += timedelta(days=1)
    day_label = "" if target.date() == local.date() else "明天 "
    return f"{day_label}{target.hour:02d}:{target.minute:02d}"


async def reminder_summary(
    session: AsyncSession,
    device_id: str,
    settings_row: DeviceSettings,
    offset_minutes: int,
    posture_interval_minutes: int,
    drink_cap: int,
    posture_cap: int,
    now: datetime | None = None,
    history_since: datetime | None = None,
) -> ReminderSummaryOut:
    current = now or utcnow()
    settings = settings_model(settings_row)
    start, end = today_bounds_utc(current, offset_minutes)
    if history_since is not None and history_since > start:
        start = history_since
    rows = list(
        (
            await session.execute(
                select(ReminderEvent)
                .where(
                    ReminderEvent.device_id == device_id,
                    ReminderEvent.occurred_at >= start,
                    ReminderEvent.occurred_at < end,
                )
                .order_by(ReminderEvent.occurred_at.desc())
            )
        ).scalars()
    )
    seen: set[str] = set()
    counts = {"drink": 0, "posture": 0}
    for row in rows:
        if row.action == "skipped":
            continue
        key = row.request_id or (f"event:{row.event_id}" if row.event_id else f"id:{row.id}")
        if key in seen:
            continue
        seen.add(key)
        if row.scene in counts:
            counts[row.scene] += 1

    last = rows[0] if rows else None
    last_at_label = "—"
    last_scene_label = "—"
    if last is not None:
        last_local = local_now(last.occurred_at, offset_minutes)
        last_at_label = f"{last_local.hour:02d}:{last_local.minute:02d}"
        last_scene_label = SCENE_LABELS.get(last.scene, last.scene)

    minute = _local_minute(current, offset_minutes)
    if settings.muted or not (
        settings.drink_reminder_enabled or settings.posture_reminder_enabled
    ):
        next_label = "已暂停"
    else:
        drink_interval = settings.drink_reminder_minutes
        posture_interval = posture_interval_minutes
        candidates: list[datetime] = []
        if settings.drink_reminder_enabled and counts["drink"] < drink_cap:
            base = settings_row.last_drink_at or current
            candidates.append(base + timedelta(minutes=drink_interval))
        if settings.posture_reminder_enabled and counts["posture"] < posture_cap:
            base = settings_row.last_posture_at or current
            candidates.append(base + timedelta(minutes=posture_interval))
        if not candidates:
            next_label = "明天"
        else:
            target = min(candidates)
            target_minute = _local_minute(target, offset_minutes)
            windows = (
                settings.drink_windows
                if target == candidates[0]
                else settings.posture_windows
            )
            if not _in_windows(target_minute, windows) or _in_dnd(
                target_minute, settings.dnd_range
            ):
                jump = _next_window_start(minute, windows)
                target_minute = jump if jump is not None else target_minute
            next_label = _label_for_minute(target_minute, offset_minutes, current)

    return ReminderSummaryOut(
        today_count=sum(counts.values()),
        last_at_label=last_at_label,
        last_scene_label=last_scene_label,
        next_at_label=next_label,
    )


async def build_app_state(
    session: AsyncSession,
    device_id: str,
    offset_minutes: int,
    posture_interval_minutes: int,
    drink_cap: int,
    posture_cap: int,
    now: datetime | None = None,
    history_since: datetime | None = None,
) -> AppStateOut:
    current = now or utcnow()
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    settings_row = await get_settings_or_default(session, device_id, current)
    settings = settings_model(settings_row)
    start, end = today_bounds_utc(current, offset_minutes)
    if history_since is not None and history_since > start:
        start = history_since
    drink_rows = list(
        (
            await session.execute(
                select(DrinkEvent)
                .where(
                    DrinkEvent.device_id == device_id,
                    DrinkEvent.occurred_at >= start,
                    DrinkEvent.occurred_at < end,
                )
                .order_by(DrinkEvent.occurred_at.desc())
                .limit(50)
            )
        ).scalars()
    )
    posture_rows = list(
        (
            await session.execute(
                select(PostureRecord)
                .where(
                    PostureRecord.device_id == device_id,
                    PostureRecord.occurred_at >= start,
                    PostureRecord.occurred_at < end,
                )
                .order_by(PostureRecord.occurred_at.desc())
                .limit(10)
            )
        ).scalars()
    )
    readings = await water_readings(
        session,
        device_id,
        6,
        settings.water_low,
        settings.water_high,
        history_since=history_since,
    )
    reminder = await reminder_summary(
        session,
        device_id,
        settings_row,
        offset_minutes,
        posture_interval_minutes,
        drink_cap,
        posture_cap,
        current,
        history_since=history_since,
    )
    return AppStateOut(
        device_id=device_id,
        ts=current,
        today_date=local_date_str(current, offset_minutes),
        device=await app_device_with_camera(session, device, current),
        drink_events=[
            DrinkEventOut(
                time=row.occurred_at,
                type=row.kind,  # type: ignore[arg-type]
                amount_ml=row.amount_ml,
                away_minutes=row.away_minutes,
            )
            for row in drink_rows
        ],
        posture_records=[
            PostureRecordOut(
                time=row.occurred_at,
                result=row.kind,  # type: ignore[arg-type]
                score=row.score,
                confidence=row.confidence,
            )
            for row in posture_rows
        ],
        water_readings=readings,
        reminder=reminder,
    )


async def build_bootstrap(
    session: AsyncSession,
    device_id: str,
    offset_minutes: int,
    user_name: str,
    posture_interval_minutes: int,
    drink_cap: int,
    posture_cap: int,
    now: datetime | None = None,
    history_since: datetime | None = None,
) -> BootstrapOut:
    current = now or utcnow()
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    settings_row = await get_or_create_settings(session, device_id, current)
    settings = settings_model(settings_row)
    return BootstrapOut(
        server_time=current,
        user=UserOut(name=user_name),
        device=await app_device_with_camera(session, device, current),
        settings=settings,
        drink_days=await drink_days(
            session,
            device_id,
            7,
            offset_minutes,
            settings.drink_goal,
            current,
            history_since=history_since,
        ),
        posture_today=await posture_today(
            session, device_id, offset_minutes, current, history_since=history_since
        ),
        water_readings=await water_readings(
            session,
            device_id,
            20,
            settings.water_low,
            settings.water_high,
            history_since=history_since,
        ),
        voices=await voice_library(session, device_id),
        reminder=await reminder_summary(
            session,
            device_id,
            settings_row,
            offset_minutes,
            posture_interval_minutes,
            drink_cap,
            posture_cap,
            current,
            history_since=history_since,
        ),
    )


async def device_options(session: AsyncSession, user_id: str) -> list[DeviceOptionOut]:
    now = utcnow()
    rows = list(
        (
            await session.execute(
                select(Device)
                .join(UserDevice, UserDevice.device_id == Device.id)
                .where(UserDevice.user_id == user_id)
                .order_by(Device.online.desc(), Device.last_seen_at.desc())
            )
        ).scalars()
    )
    return [
        DeviceOptionOut(
            id=row.id,
            name=row.name,
            model=row.hardware_model or row.model,
            online=row.online,
            last_seen_at=row.last_seen_at,
            last_seen_label=relative_label(row.last_seen_at, now),
            weight_g=row.weight_g,
            tds_ppm=row.tds_ppm,
            battery_pct=row.battery_pct,
        )
        for row in rows
    ]
