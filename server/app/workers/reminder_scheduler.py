from __future__ import annotations

import asyncio
import logging
from datetime import datetime, timedelta
from typing import Any
from uuid import uuid4

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.time import utcnow
from app.db.models import Device, DeviceSettings, ReminderEvent, VoiceClip
from app.mqtt.client import MqttService
from app.mqtt.topics import topic_for
from app.services.app_service import (
    SCENES,
    local_now,
    record_reminder_sent,
    selected_voice_id,
    settings_model,
    today_bounds_utc,
)
from app.services.app_state_service import AppStatePublisher

logger = logging.getLogger(__name__)

GATE_ALLOWED = "allowed"


def _in_windows(minute: int, windows: list[Any]) -> bool:
    return any(item.start <= minute < item.end for item in windows)


def _in_dnd(minute: int, dnd: Any) -> bool:
    return dnd is not None and dnd.start <= minute < dnd.end


def evaluate_reminder_gate(
    *,
    scene_enabled: bool,
    muted: bool,
    now_minute: int,
    windows: list[Any],
    dnd_range: Any,
    today_count: int,
    daily_cap: int,
    last_at: datetime | None,
    now: datetime,
    cooldown: timedelta,
) -> str:
    if not scene_enabled:
        return "scene_off"
    if muted:
        return "muted"
    if not _in_windows(now_minute, windows):
        return "outside_window"
    if _in_dnd(now_minute, dnd_range):
        return "do_not_disturb"
    if today_count >= daily_cap:
        return "daily_cap"
    if last_at is not None and now - last_at < cooldown:
        return "cooling_down"
    return GATE_ALLOWED


async def _counts_today(
    session: AsyncSession,
    device_id: str,
    now: datetime,
    offset_minutes: int,
) -> dict[str, int]:
    start, end = today_bounds_utc(now, offset_minutes)
    rows = list(
        (
            await session.execute(
                select(ReminderEvent).where(
                    ReminderEvent.device_id == device_id,
                    ReminderEvent.occurred_at >= start,
                    ReminderEvent.occurred_at < end,
                    ReminderEvent.action != "skipped",
                )
            )
        ).scalars()
    )
    seen: set[str] = set()
    counts = {scene: 0 for scene in SCENES}
    for row in rows:
        if (row.request_id or "").startswith("check-"):
            # 抽查触发的即时播报不算定时提醒的次数（不占每日上限）
            continue
        key = row.request_id or (
            f"event:{row.event_id}" if row.event_id else f"id:{row.id}"
        )
        if key in seen:
            continue
        seen.add(key)
        if row.scene in counts:
            counts[row.scene] += 1
    return counts


def _cooldown(settings: Any, base_minutes: int) -> timedelta:
    return timedelta(minutes=base_minutes)


class ReminderScheduler:
    def __init__(
        self,
        settings: Settings,
        session_factory: async_sessionmaker[AsyncSession],
        publisher: AppStatePublisher,
    ) -> None:
        self.settings = settings
        self.session_factory = session_factory
        self.publisher = publisher
        self.mqtt: MqttService | None = None
        self._stopping = asyncio.Event()

    def attach(self, mqtt: MqttService) -> None:
        self.mqtt = mqtt

    async def stop(self) -> None:
        self._stopping.set()

    async def run(self) -> None:
        while not self._stopping.is_set():
            try:
                await self.tick()
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001
                logger.exception("Reminder scheduler tick failed")
            try:
                await asyncio.wait_for(
                    self._stopping.wait(),
                    timeout=max(5, self.settings.reminder_tick_seconds),
                )
            except TimeoutError:
                pass

    async def tick(self, now: datetime | None = None) -> int:
        mqtt = self.mqtt
        if mqtt is None or not mqtt.is_connected:
            return 0
        current = now or utcnow()
        changed: list[str] = []
        async with self.session_factory() as session:
            rows = (
                await session.execute(
                    select(DeviceSettings, Device)
                    .join(Device, DeviceSettings.device_id == Device.id)
                    .where(Device.online.is_(True))
                )
            ).all()
            for settings_row, device in rows:
                if await self._tick_device(session, settings_row, device, current):
                    changed.append(device.id)
            await session.commit()
        for device_id in changed:
            await self.publisher.publish(device_id)
        return len(changed)

    async def _tick_device(
        self,
        session: AsyncSession,
        settings_row: DeviceSettings,
        device: Device,
        now: datetime,
    ) -> bool:
        if self.mqtt is None:
            return False
        settings = settings_model(settings_row)
        if settings.muted:
            return False
        if not (
            settings.drink_reminder_enabled or settings.posture_reminder_enabled
        ):
            return False

        offset = self.settings.app_timezone_offset_minutes
        local = local_now(now, offset)
        now_minute = local.hour * 60 + local.minute
        cooldown = _cooldown(settings, self.settings.reminder_cooldown_minutes)
        counts = await _counts_today(session, device.id, now, offset)

        last_drink = settings_row.last_drink_at
        last_posture = settings_row.last_posture_at

        drink_interval = timedelta(minutes=settings.drink_reminder_minutes)
        posture_interval = timedelta(
            minutes=self.settings.posture_interval_minutes
        )

        drink_gate = evaluate_reminder_gate(
            scene_enabled=settings.drink_reminder_enabled,
            muted=settings.muted,
            now_minute=now_minute,
            windows=settings.drink_windows,
            dnd_range=settings.dnd_range,
            today_count=counts.get("drink", 0),
            daily_cap=settings.drink_daily_cap,
            last_at=last_drink,
            now=now,
            cooldown=cooldown,
        )
        posture_gate = evaluate_reminder_gate(
            scene_enabled=settings.posture_reminder_enabled,
            muted=settings.muted,
            now_minute=now_minute,
            windows=settings.posture_windows,
            dnd_range=settings.dnd_range,
            today_count=counts.get("posture", 0),
            daily_cap=settings.posture_daily_cap,
            last_at=last_posture,
            now=now,
            cooldown=cooldown,
        )
        drink_due = drink_gate == GATE_ALLOWED and (
            last_drink is None or now - last_drink >= drink_interval
        )
        posture_due = posture_gate == GATE_ALLOWED and (
            last_posture is None or now - last_posture >= posture_interval
        )
        if not drink_due and not posture_due:
            return False

        scene = "posture" if posture_due else "drink"
        if drink_due and posture_due:
            # Posture wins; consume the drink slot so it is not replayed.
            settings_row.last_drink_at = now

        request_id = str(uuid4())
        voice_id = await selected_voice_id(session, device.id, scene)
        clip = await session.get(VoiceClip, voice_id) if voice_id else None
        audio_url = None
        if clip is not None and clip.audio_path:
            audio_url = (
                f"{self.settings.public_base_url.rstrip('/')}"
                f"/api/v1/device/voices/{clip.id}.wav"
            )
        await self.mqtt.publish(
            topic_for(self.settings, device.id, "reminder/command"),
            {
                "v": 1,
                "type": "reminder",
                "request_id": request_id,
                "scene": scene,
                "voice_id": voice_id,
                "audio_url": audio_url,
                "text": clip.name if clip is not None else None,
                "fallback": "内置提示音",
                "issued_at": now.isoformat(),
            },
        )
        if scene == "drink":
            settings_row.last_drink_at = now
        else:
            settings_row.last_posture_at = now
        settings_row.updated_at = now
        await record_reminder_sent(
            session,
            device_id=device.id,
            scene=scene,
            request_id=request_id,
            voice_id=voice_id,
            now=now,
        )
        return True
