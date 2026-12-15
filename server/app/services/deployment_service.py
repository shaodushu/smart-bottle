from __future__ import annotations

from datetime import datetime, timedelta

from fastapi import HTTPException
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.constants import (
    ACTIVE_TASK_STATUSES,
    TERMINAL_TASK_STATUSES,
    DeploymentStatus,
    DeviceEventType,
    TaskStatus,
)
from app.core.time import utcnow
from app.db.models import Deployment, Device, FirmwareRelease, UpgradeTask
from app.schemas.deployment import (
    DeploymentDetailOut,
    DeploymentOut,
    FirmwareBrief,
    TargetBrief,
    TaskDevice,
    TaskOut,
)
from app.services.event_service import add_device_event

ACTIVE_VALUES = [item.value for item in ACTIVE_TASK_STATUSES]
TERMINAL_VALUES = [item.value for item in TERMINAL_TASK_STATUSES]


async def get_firmware_or_404(session: AsyncSession, firmware_id: str) -> FirmwareRelease:
    release = await session.get(FirmwareRelease, firmware_id)
    if release is None or release.deleted_at is not None:
        raise HTTPException(status_code=404, detail="固件不存在")
    return release


async def _resolve_targets(
    session: AsyncSession,
    firmware: FirmwareRelease,
    *,
    target_type: str,
    device_ids: list[str] | None,
    online_only: bool,
    exclude_current_version: bool,
    max_targets: int,
) -> tuple[list[Device], list[str]]:
    if target_type not in {"all", "devices"}:
        raise HTTPException(status_code=422, detail="未知的目标类型")

    devices: list[Device]
    if target_type == "devices":
        ids = list(dict.fromkeys(device_ids or []))
        if not ids:
            raise HTTPException(status_code=422, detail="请选择目标设备")
        if len(ids) > max_targets:
            raise HTTPException(status_code=422, detail=f"目标设备不能超过 {max_targets} 台")
        result = await session.execute(select(Device).where(Device.id.in_(ids)))
        devices = list(result.scalars())
        found = {item.id for item in devices}
        missing = [item for item in ids if item not in found]
        if missing:
            raise HTTPException(status_code=422, detail=f"设备不存在：{', '.join(missing[:5])}")
        mismatched = [
            item.id
            for item in devices
            if (item.hardware_model or item.model) != firmware.model
        ]
        if mismatched:
            raise HTTPException(
                status_code=422,
                detail=f"设备型号与固件不匹配：{', '.join(mismatched[:5])}",
            )
    else:
        statement = select(Device).where(
            or_(Device.model == firmware.model, Device.hardware_model == firmware.model)
        )
        devices = list((await session.execute(statement)).scalars())

    if online_only:
        devices = [item for item in devices if item.online]
    if exclude_current_version:
        devices = [item for item in devices if item.fw_version != firmware.version]
    if len(devices) > max_targets:
        raise HTTPException(status_code=422, detail=f"目标设备不能超过 {max_targets} 台")

    active_result = await session.execute(
        select(UpgradeTask.device_id).where(
            UpgradeTask.device_id.in_([item.id for item in devices] or [""]),
            UpgradeTask.status.in_(ACTIVE_VALUES),
        )
    )
    busy = set(active_result.scalars())
    targets = [item for item in devices if item.id not in busy]
    skipped = [item.id for item in devices if item.id in busy]
    return targets, skipped


async def create_deployment(
    session: AsyncSession,
    *,
    firmware_id: str,
    name: str | None,
    target_type: str,
    device_ids: list[str] | None,
    online_only: bool,
    exclude_current_version: bool,
    created_by_id: int | None,
    settings: Settings,
) -> tuple[Deployment, list[str]]:
    firmware = await get_firmware_or_404(session, firmware_id)
    targets, skipped = await _resolve_targets(
        session,
        firmware,
        target_type=target_type,
        device_ids=device_ids,
        online_only=online_only,
        exclude_current_version=exclude_current_version,
        max_targets=settings.max_deployment_targets,
    )
    if not targets:
        detail = "目标设备均在升级中，请稍后重试" if skipped else "没有符合条件的设备"
        raise HTTPException(status_code=409, detail=detail)
    if len(targets) > settings.max_deployment_targets:
        raise HTTPException(
            status_code=422,
            detail=f"目标设备不能超过 {settings.max_deployment_targets} 台",
        )

    deployment = Deployment(
        name=(name or f"升级到 v{firmware.version}")[:128],
        firmware_id=firmware.id,
        target_type=target_type,
        target_device_ids=[item.id for item in targets],
        online_only=online_only,
        exclude_current_version=exclude_current_version,
        status=DeploymentStatus.PENDING.value,
        created_by_id=created_by_id,
        total_count=len(targets),
        pending_count=len(targets),
    )
    session.add(deployment)
    await session.flush()

    for device in targets:
        session.add(
            UpgradeTask(
                deployment_id=deployment.id,
                device_id=device.id,
                firmware_id=firmware.id,
                status=TaskStatus.PENDING.value,
                from_version=device.fw_version,
                to_version=firmware.version,
            )
        )
    await session.commit()
    await session.refresh(deployment)
    return deployment, skipped


def _status_for_counts(
    deployment: Deployment,
    *,
    total: int,
    pending: int,
    in_progress: int,
    success: int,
    failed: int,
    cancelled: int,
    now: datetime,
) -> str:
    if deployment.cancel_requested_at is not None and in_progress == 0 and pending == 0:
        if success > 0 and (failed > 0 or cancelled > 0):
            return DeploymentStatus.PARTIAL.value
        if success > 0:
            return DeploymentStatus.SUCCESS.value
        return DeploymentStatus.CANCELLED.value
    if total == 0:
        return DeploymentStatus.PENDING.value
    if success == total:
        return DeploymentStatus.SUCCESS.value
    if cancelled == total:
        return DeploymentStatus.CANCELLED.value
    if success + failed + cancelled == total:
        if success == 0:
            return DeploymentStatus.FAILED.value
        return DeploymentStatus.PARTIAL.value
    if in_progress > 0:
        return DeploymentStatus.RUNNING.value
    if pending == total:
        return DeploymentStatus.PENDING.value
    return DeploymentStatus.RUNNING.value


async def refresh_deployment(session: AsyncSession, deployment: Deployment) -> Deployment:
    result = await session.execute(
        select(UpgradeTask.status, func.count())
        .where(UpgradeTask.deployment_id == deployment.id)
        .group_by(UpgradeTask.status)
    )
    counts = {row[0]: row[1] for row in result.all()}
    total = sum(counts.values())
    pending = counts.get(TaskStatus.PENDING.value, 0)
    in_progress = sum(counts.get(item, 0) for item in ACTIVE_VALUES)
    success = counts.get(TaskStatus.SUCCESS.value, 0)
    failed = counts.get(TaskStatus.FAILED.value, 0)
    cancelled = counts.get(TaskStatus.CANCELLED.value, 0)
    now = utcnow()

    deployment.total_count = total
    deployment.pending_count = pending
    deployment.in_progress_count = in_progress
    deployment.success_count = success
    deployment.failed_count = failed
    deployment.cancelled_count = cancelled
    deployment.status = _status_for_counts(
        deployment,
        total=total,
        pending=pending,
        in_progress=in_progress,
        success=success,
        failed=failed,
        cancelled=cancelled,
        now=now,
    )
    if in_progress > 0 and deployment.started_at is None:
        deployment.started_at = now
    if in_progress == 0 and pending == 0 and deployment.completed_at is None:
        deployment.completed_at = now
    if deployment.status in {
        DeploymentStatus.PENDING.value,
        DeploymentStatus.RUNNING.value,
    }:
        deployment.completed_at = None
    deployment.updated_at = now
    return deployment


async def retry_deployment(
    session: AsyncSession,
    deployment: Deployment,
    device_ids: list[str] | None,
) -> tuple[int, int]:
    statement = select(UpgradeTask).where(
        UpgradeTask.deployment_id == deployment.id,
        UpgradeTask.status.in_([TaskStatus.FAILED.value, TaskStatus.CANCELLED.value]),
    )
    if device_ids:
        statement = statement.where(UpgradeTask.device_id.in_(device_ids))
    tasks = list((await session.execute(statement)).scalars())
    if not tasks:
        raise HTTPException(status_code=409, detail="没有可重试的任务")

    device_result = await session.execute(
        select(Device).where(Device.id.in_([task.device_id for task in tasks]))
    )
    devices = {item.id: item for item in device_result.scalars()}
    now = utcnow()
    for task in tasks:
        task.attempt += 1
        task.status = TaskStatus.PENDING.value
        task.progress = 0
        task.error_code = None
        task.error_message = None
        task.sent_at = None
        task.started_at = None
        task.last_report_at = None
        task.completed_at = None
        task.cancel_requested_at = None
        device = devices.get(task.device_id)
        task.from_version = device.fw_version if device else None
        task.updated_at = now
    deployment.cancel_requested_at = None
    deployment.completed_at = None
    await refresh_deployment(session, deployment)
    await session.commit()

    skipped = 0
    if device_ids:
        retryable_ids = {task.device_id for task in tasks}
        skipped = len([item for item in set(device_ids) if item not in retryable_ids])
    return len(tasks), skipped


async def cancel_deployment(
    session: AsyncSession,
    deployment: Deployment,
) -> tuple[int, int, str]:
    result = await session.execute(
        select(UpgradeTask).where(
            UpgradeTask.deployment_id == deployment.id,
            UpgradeTask.status.not_in(TERMINAL_VALUES),
        )
    )
    tasks = list(result.scalars())
    now = utcnow()
    cancelled = 0
    applying = 0
    for task in tasks:
        if task.status == TaskStatus.APPLYING.value:
            applying += 1
            continue
        task.status = TaskStatus.CANCELLED.value
        task.cancel_requested_at = now
        task.completed_at = now
        task.updated_at = now
        cancelled += 1
    if cancelled == 0:
        raise HTTPException(
            status_code=409,
            detail="正在写入固件的任务无法取消，请等待完成" if applying else "没有可取消的任务",
        )
    deployment.cancel_requested_at = now
    await refresh_deployment(session, deployment)
    await session.commit()
    return cancelled, applying, deployment.status


async def handle_progress(
    session: AsyncSession,
    device_id: str,
    payload: dict,
) -> UpgradeTask | None:
    task_id = str(payload.get("task_id") or "")
    if not task_id:
        return None
    task = await session.get(UpgradeTask, task_id)
    if task is None or task.device_id != device_id:
        return None
    attempt = payload.get("attempt")
    if attempt is not None and int(attempt) != task.attempt:
        return None
    if task.status in TERMINAL_VALUES:
        return task

    state = str(payload.get("state") or "")
    allowed = {
        TaskStatus.DOWNLOADING.value,
        TaskStatus.VERIFYING.value,
        TaskStatus.APPLYING.value,
    }
    if state in allowed:
        rank = {
            TaskStatus.PENDING.value: 0,
            TaskStatus.SENT.value: 1,
            TaskStatus.DOWNLOADING.value: 2,
            TaskStatus.VERIFYING.value: 3,
            TaskStatus.APPLYING.value: 4,
        }
        if rank[state] >= rank.get(task.status, 0):
            task.status = state
    progress = payload.get("progress")
    if progress is not None:
        try:
            task.progress = max(task.progress, min(100, max(0, int(progress))))
        except (TypeError, ValueError):
            pass
    now = utcnow()
    task.last_report_at = now
    if task.started_at is None:
        task.started_at = now
    task.updated_at = now
    if task.progress >= 100 and task.status in {
        TaskStatus.DOWNLOADING.value,
        TaskStatus.VERIFYING.value,
    }:
        task.progress = 99 if task.status == TaskStatus.DOWNLOADING.value else 100
    deployment = await session.get(Deployment, task.deployment_id)
    if deployment is not None:
        await refresh_deployment(session, deployment)
    await session.commit()
    return task


async def handle_result(
    session: AsyncSession,
    device_id: str,
    payload: dict,
) -> UpgradeTask | None:
    task_id = str(payload.get("task_id") or "")
    if not task_id:
        return None
    task = await session.get(UpgradeTask, task_id)
    if task is None or task.device_id != device_id:
        return None
    attempt = payload.get("attempt")
    if attempt is not None and int(attempt) != task.attempt:
        return None
    if task.status in TERMINAL_VALUES:
        return task

    state = str(payload.get("state") or "")
    now = utcnow()
    if state == "success":
        task.status = TaskStatus.SUCCESS.value
        task.progress = 100
        task.completed_at = now
        task.last_report_at = now
        task.error_code = None
        task.error_message = None
        device = await session.get(Device, device_id)
        if device is not None and (
            task.from_version is None or device.fw_version == task.from_version
        ):
            old_version = device.fw_version
            device.fw_version = task.to_version
            device.updated_at = now
            if old_version != task.to_version:
                await add_device_event(
                    session,
                    device_id,
                    DeviceEventType.FW_CHANGED.value,
                    f"固件版本 {old_version or '未知'} → {task.to_version}",
                    {"from": old_version, "to": task.to_version},
                )
        await add_device_event(
            session,
            device_id,
            DeviceEventType.OTA_SUCCESS.value,
            f"升级到 v{task.to_version} 成功",
            {"task_id": task.id, "version": task.to_version},
        )
    elif state == "failed":
        task.status = TaskStatus.FAILED.value
        task.error_code = str(payload.get("error_code") or "device_failed")[:64]
        task.error_message = str(payload.get("error_message") or "")[:512] or None
        task.completed_at = now
        task.last_report_at = now
        await add_device_event(
            session,
            device_id,
            DeviceEventType.OTA_FAILED.value,
            f"升级失败：{task.error_message or task.error_code}",
            {
                "task_id": task.id,
                "error_code": task.error_code,
                "error_message": task.error_message,
            },
        )
    else:
        return task

    deployment = await session.get(Deployment, task.deployment_id)
    if deployment is not None:
        await refresh_deployment(session, deployment)
    await session.commit()
    return task


async def mark_tasks_timed_out(session: AsyncSession, settings: Settings) -> int:
    cutoff = utcnow() - timedelta(seconds=settings.task_total_timeout_seconds)
    last_activity = func.coalesce(
        UpgradeTask.last_report_at,
        UpgradeTask.sent_at,
        UpgradeTask.started_at,
        UpgradeTask.created_at,
    )
    result = await session.execute(
        select(UpgradeTask).where(
            UpgradeTask.status.in_(ACTIVE_VALUES),
            last_activity < cutoff,
        )
    )
    tasks = list(result.scalars())
    now = utcnow()
    deployment_ids = set()
    for task in tasks:
        task.status = TaskStatus.FAILED.value
        task.error_code = "timeout"
        task.error_message = "升级超时，设备长时间未回报"
        task.completed_at = now
        task.updated_at = now
        deployment_ids.add(task.deployment_id)
        await add_device_event(
            session,
            task.device_id,
            DeviceEventType.OTA_FAILED.value,
            "升级超时",
            {"task_id": task.id},
        )
    for deployment_id in deployment_ids:
        deployment = await session.get(Deployment, deployment_id)
        if deployment is not None:
            await refresh_deployment(session, deployment)
    return len(tasks)


async def build_deployment_out(session: AsyncSession, deployment: Deployment) -> DeploymentOut:
    firmware = await session.get(FirmwareRelease, deployment.firmware_id)
    total = deployment.total_count or 0
    progress = round(100 * deployment.success_count / total) if total else 0
    return DeploymentOut(
        id=deployment.id,
        name=deployment.name,
        status=deployment.status,
        firmware=FirmwareBrief(
            id=firmware.id if firmware else deployment.firmware_id,
            version=firmware.version if firmware else "",
            model=firmware.model if firmware else "",
        ),
        target=TargetBrief(
            type=deployment.target_type,
            device_ids=deployment.target_device_ids,
            online_only=deployment.online_only,
            exclude_current_version=deployment.exclude_current_version,
        ),
        total_count=deployment.total_count,
        pending_count=deployment.pending_count,
        in_progress_count=deployment.in_progress_count,
        success_count=deployment.success_count,
        failed_count=deployment.failed_count,
        cancelled_count=deployment.cancelled_count,
        progress_percent=progress,
        cancel_requested_at=deployment.cancel_requested_at,
        created_at=deployment.created_at,
        started_at=deployment.started_at,
        completed_at=deployment.completed_at,
        updated_at=deployment.updated_at,
    )


async def build_task_out(session: AsyncSession, task: UpgradeTask) -> TaskOut:
    device = await session.get(Device, task.device_id)
    return TaskOut(
        id=task.id,
        deployment_id=task.deployment_id,
        attempt=task.attempt,
        status=task.status,
        progress=task.progress,
        from_version=task.from_version,
        to_version=task.to_version,
        sent_at=task.sent_at,
        started_at=task.started_at,
        last_report_at=task.last_report_at,
        completed_at=task.completed_at,
        error_code=task.error_code,
        error_message=task.error_message,
        cancel_requested_at=task.cancel_requested_at,
        created_at=task.created_at,
        device=TaskDevice(
            id=device.id,
            name=device.name,
            model=device.hardware_model or device.model,
            online=device.online,
        )
        if device
        else None,
    )


async def build_deployment_detail(
    session: AsyncSession,
    deployment: Deployment,
    tasks: list[UpgradeTask],
) -> DeploymentDetailOut:
    base = await build_deployment_out(session, deployment)
    task_out = [await build_task_out(session, task) for task in tasks]
    return DeploymentDetailOut(**base.model_dump(), tasks=task_out)


async def active_task_for_device(session: AsyncSession, device_id: str) -> UpgradeTask | None:
    result = await session.execute(
        select(UpgradeTask)
        .where(
            UpgradeTask.device_id == device_id,
            UpgradeTask.status.in_(ACTIVE_VALUES),
        )
        .order_by(UpgradeTask.created_at.desc())
        .limit(1)
    )
    return result.scalar_one_or_none()


async def active_tasks_for_devices(
    session: AsyncSession, device_ids: list[str]
) -> dict[str, UpgradeTask]:
    if not device_ids:
        return {}
    result = await session.execute(
        select(UpgradeTask)
        .where(
            UpgradeTask.device_id.in_(device_ids),
            UpgradeTask.status.in_(ACTIVE_VALUES),
        )
        .order_by(UpgradeTask.created_at.desc())
    )
    active: dict[str, UpgradeTask] = {}
    for task in result.scalars():
        active.setdefault(task.device_id, task)
    return active
