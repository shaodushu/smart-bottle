from __future__ import annotations

import logging
import secrets
from datetime import timedelta

from fastapi import HTTPException
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.constants import (
    CAMERA_MODELS,
    PROVISIONING_MODELS,
    DeviceEventType,
    DeviceStatus,
    OfflineReason,
    ProvisioningTaskStatus,
)
from app.core.security import (
    constant_time_equals,
    generate_email_code,
    hash_activation_token,
    hash_claim_code,
)
from app.core.time import utcnow
from app.db.models import Device, DeviceEvent, ProvisioningTask, UserDevice
from app.services.device_service import normalize_device_id, normalize_model
from app.services.email_service import send_code_email
from app.services.event_service import add_device_event
from app.services.mqtt_admin import DynsecAdmin

logger = logging.getLogger(__name__)

def _normalize_model(raw: str | None) -> str:
    value = str(raw or "").strip().lower()
    if value not in PROVISIONING_MODELS:
        raise HTTPException(status_code=422, detail="不支持的设备型号")
    return value


async def create_task(
    session: AsyncSession,
    settings: Settings,
    *,
    device_id: str,
    model: str,
    name: str | None = None,
    wifi_ssid: str | None = None,
    wifi_pass: str | None = None,
    firmware_version: str | None = None,
    rework: bool = False,
    created_by_id: int | None = None,
) -> tuple[ProvisioningTask, Device]:
    normalized = normalize_device_id(device_id)
    task_model = _normalize_model(model)
    now = utcnow()
    device = await session.get(Device, normalized)
    if device is None:
        device = Device(
            id=normalized,
            name=(name or normalized)[:128],
            model=normalize_model(task_model),
            online=False,
            offline_reason=OfflineReason.NEVER.value,
            first_seen_at=now,
            created_at=now,
            updated_at=now,
            status=DeviceStatus.PENDING.value,
            claim_required=True,
            hardware_model=task_model,
        )
        session.add(device)
        await session.flush()
        await add_device_event(
            session,
            device.id,
            DeviceEventType.REGISTERED.value,
            "设备预建",
            {"model": task_model},
        )
    elif device.status in (
        DeviceStatus.BOUND.value,
        DeviceStatus.DISABLED.value,
        DeviceStatus.RETIRED.value,
    ):
        raise HTTPException(status_code=409, detail="设备已绑定或已停用，不能创建烧录任务")
    elif name and device.name == device.id:
        device.name = name[:128]

    device.hardware_model = task_model

    if rework and device.status == DeviceStatus.BOUND.value:
        raise HTTPException(status_code=409, detail="设备已绑定，请先解绑再重工")

    token = secrets.token_hex(16)
    device.claim_required = True
    device.activation_token_hash = hash_activation_token(
        settings.credential_secret, normalized, token
    )
    device.claim_code_hash = None
    device.claim_code_expires_at = None
    device.claim_code_sent_at = None
    device.claim_code_attempts = 0
    device.provisioned_at = None
    if device.status not in (DeviceStatus.ACTIVE.value, DeviceStatus.PENDING.value):
        device.status = DeviceStatus.PENDING.value

    task = ProvisioningTask(
        device_id=normalized,
        model=task_model,
        status=ProvisioningTaskStatus.PENDING.value,
        mqtt_username=normalized,
        mqtt_password=token,
        wifi_ssid=wifi_ssid,
        wifi_pass=wifi_pass,
        firmware_version=firmware_version,
        created_by_id=created_by_id,
    )
    session.add(task)
    await session.flush()

    admin = DynsecAdmin(settings)
    if admin.enabled:
        try:
            await admin.ensure_device(normalized, token)
        except Exception as exc:  # noqa: BLE001 - no broker = no usable task
            await session.rollback()
            raise HTTPException(
                status_code=503, detail="MQTT 设备凭证创建失败，请稍后重试"
            ) from exc

    await session.commit()
    await session.refresh(task)
    await session.refresh(device)
    return task, device


async def fetch_task(
    session: AsyncSession, task_id: str
) -> tuple[ProvisioningTask, Device]:
    task = await session.get(ProvisioningTask, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="任务不存在")
    if task.status == ProvisioningTaskStatus.SUCCESS.value:
        raise HTTPException(status_code=409, detail="任务已完成，不能重复拉取")
    device = await session.get(Device, task.device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="任务对应的设备不存在")
    if task.status == ProvisioningTaskStatus.PENDING.value:
        task.status = ProvisioningTaskStatus.FETCHED.value
    task.fetched_at = utcnow()
    await session.commit()
    await session.refresh(task)
    return task, device


async def report_result(
    session: AsyncSession,
    settings: Settings,
    *,
    task_id: str,
    result: str,
    station_id: str | None = None,
    fw_version: str | None = None,
    firmware_sha256: str | None = None,
    error: str | None = None,
) -> tuple[ProvisioningTask, Device]:
    task = await session.get(ProvisioningTask, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="任务不存在")
    device = await session.get(Device, task.device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="任务对应的设备不存在")

    if task.status == ProvisioningTaskStatus.SUCCESS.value:
        return task, device

    now = utcnow()
    task.station_id = station_id
    task.result = result
    task.fw_version = fw_version
    task.firmware_sha256 = firmware_sha256
    task.error = error

    if result == "success":
        task.status = ProvisioningTaskStatus.SUCCESS.value
        task.flashed_at = now
        # The station has already written the credential; drop the copy.
        task.mqtt_password = ""
        device.provisioned_at = now
        await add_device_event(
            session,
            device.id,
            DeviceEventType.PROVISIONED.value,
            "烧录完成",
            {
                "task_id": task.id,
                "station_id": station_id,
                "fw_version": fw_version,
                "sha256": firmware_sha256,
            },
        )
    else:
        task.status = ProvisioningTaskStatus.FAILED.value
    await session.commit()
    await session.refresh(task)
    return task, device


def _status_active(device: Device) -> bool:
    return device.status in (
        DeviceStatus.ACTIVE.value,
        DeviceStatus.BOUND.value,
    )


async def activate_device(
    session: AsyncSession,
    settings: Settings,
    *,
    device_id: str,
    activation_token: str,
    fw_version: str | None = None,
    model: str | None = None,
) -> Device:
    normalized = normalize_device_id(device_id)
    device = await session.get(Device, normalized)
    if device is None or not device.activation_token_hash:
        raise HTTPException(status_code=404, detail="设备不存在或激活失败")

    expected = hash_activation_token(
        settings.credential_secret, normalized, activation_token
    )
    if not constant_time_equals(expected, device.activation_token_hash):
        raise HTTPException(status_code=401, detail="设备激活失败")

    now = utcnow()
    if device.status in (DeviceStatus.DISABLED.value, DeviceStatus.RETIRED.value):
        raise HTTPException(status_code=403, detail="设备已停用")

    changed = False
    if device.status == DeviceStatus.PENDING.value:
        device.status = DeviceStatus.ACTIVE.value
        device.activated_at = now
        changed = True
    if device.activated_at is None:
        device.activated_at = now
    if fw_version:
        device.fw_version = fw_version[:32]
    if model:
        device.model = normalize_model(model)
        if model.strip().lower() in PROVISIONING_MODELS:
            device.hardware_model = model.strip().lower()
    device.updated_at = now

    if changed:
        await add_device_event(
            session,
            device.id,
            DeviceEventType.ACTIVATED.value,
            "设备连网激活",
            {"fw_version": fw_version},
        )
    await session.commit()
    return device


async def request_claim_code(
    session: AsyncSession,
    settings: Settings,
    *,
    device_id: str,
    user_email: str,
    user_id: str,
    skip_owner_check: bool = False,
) -> Device:
    normalized = normalize_device_id(device_id)
    device = await session.get(Device, normalized)
    if device is None or not _status_active(device):
        raise HTTPException(status_code=404, detail="设备不存在或暂不可认领")
    if (device.hardware_model or device.model) in CAMERA_MODELS:
        raise HTTPException(status_code=409, detail="摄像头设备不能绑定账号，请关联到水杯主设备")
    if not device.claim_required:
        raise HTTPException(status_code=409, detail="该设备使用旧绑定码，请直接输入绑定码")

    if not skip_owner_check:
        owner = await session.scalar(
            select(UserDevice.user_id).where(UserDevice.device_id == device.id)
        )
        if owner is not None:
            raise HTTPException(status_code=409, detail="设备已被绑定")

    now = utcnow()
    if device.claim_code_sent_at is not None:
        elapsed = (now - device.claim_code_sent_at).total_seconds()
        if elapsed < settings.claim_code_cooldown_seconds:
            raise HTTPException(status_code=429, detail="认领码发送太频繁，请稍后再试")

    hour_ago = now - timedelta(hours=1)
    sent_last_hour = await session.scalar(
        select(func.count(DeviceEvent.id)).where(
            DeviceEvent.device_id == device.id,
            DeviceEvent.type == DeviceEventType.CLAIM_CODE_SENT.value,
            DeviceEvent.created_at >= hour_ago,
        )
    )
    if (sent_last_hour or 0) >= settings.claim_code_hourly_limit:
        raise HTTPException(status_code=429, detail="本小时认领码次数已用完，请稍后再试")

    code = generate_email_code()
    device.claim_code_hash = hash_claim_code(
        settings.credential_secret, device.id, code
    )
    device.claim_code_expires_at = now + timedelta(
        seconds=settings.claim_code_ttl_seconds
    )
    device.claim_code_sent_at = now
    device.claim_code_attempts = 0
    device.updated_at = now
    await add_device_event(
        session,
        device.id,
        DeviceEventType.CLAIM_CODE_SENT.value,
        "认领码已发送",
        {"user_id": user_id, "email": user_email},
    )
    await session.commit()

    await send_code_email(
        settings,
        user_email,
        code,
        "claim",
        ttl_seconds=settings.claim_code_ttl_seconds,
    )
    return device


async def verify_claim_code(
    session: AsyncSession,
    settings: Settings,
    *,
    device: Device,
    code: str,
) -> bool:
    now = utcnow()
    if (
        not device.claim_code_hash
        or device.claim_code_expires_at is None
        or device.claim_code_expires_at <= now
    ):
        return False
    if device.claim_code_attempts >= settings.claim_code_max_attempts:
        return False

    device.claim_code_attempts += 1
    expected = hash_claim_code(settings.credential_secret, device.id, code)
    if not constant_time_equals(expected, device.claim_code_hash):
        if device.claim_code_attempts >= settings.claim_code_max_attempts:
            device.claim_code_hash = None
            device.claim_code_expires_at = None
        return False

    device.claim_code_hash = None
    device.claim_code_expires_at = None
    device.claim_code_sent_at = None
    device.claim_code_attempts = 0
    return True


async def revoke_device(
    session: AsyncSession, settings: Settings, *, device_id: str
) -> Device:
    normalized = normalize_device_id(device_id)
    device = await session.get(Device, normalized)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    if device.status == DeviceStatus.RETIRED.value:
        return device
    device.status = DeviceStatus.DISABLED.value
    device.updated_at = utcnow()
    await add_device_event(
        session, device.id, DeviceEventType.REVOKED.value, "设备已吊销"
    )
    admin = DynsecAdmin(settings)
    if admin.enabled:
        try:
            await admin.disable(normalized)
        except Exception:  # noqa: BLE001 - DB state is authoritative
            logger.warning("dynsec disable 失败: %s", normalized)
    await session.commit()
    return device
