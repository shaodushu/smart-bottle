from __future__ import annotations

from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.constants import ACTIVE_TASK_STATUSES, DeploymentStatus, TaskStatus
from app.core.time import utcnow
from app.db.models import Deployment, Device, DeviceEvent, FirmwareRelease, UpgradeTask

ACTIVE_VALUES = [item.value for item in ACTIVE_TASK_STATUSES]


async def build_stats(
    session: AsyncSession,
    settings: Settings,
    *,
    mqtt_connected: bool,
    uptime_s: int,
) -> dict:
    now = utcnow()
    since = now - timedelta(hours=24)

    total_devices = await session.scalar(select(func.count(Device.id))) or 0
    online_devices = (
        await session.scalar(select(func.count(Device.id)).where(Device.online.is_(True))) or 0
    )

    by_model_result = await session.execute(
        select(Device.model, func.count(Device.id), func.sum(Device.online)).group_by(Device.model)
    )
    by_model = [
        {"model": row[0], "count": row[1], "online": int(row[2] or 0)}
        for row in by_model_result.all()
    ]

    fw_result = await session.execute(
        select(Device.model, Device.fw_version, func.count(Device.id))
        .group_by(Device.model, Device.fw_version)
        .order_by(Device.model, Device.fw_version)
    )
    firmware_versions = [
        {"model": row[0], "version": row[1], "count": row[2]} for row in fw_result.all()
    ]

    firmware_total = (
        await session.scalar(
            select(func.count(FirmwareRelease.id)).where(FirmwareRelease.deleted_at.is_(None))
        )
        or 0
    )
    latest_fw_result = await session.execute(
        select(FirmwareRelease).order_by(FirmwareRelease.created_at.desc())
    )
    latest_by_model: dict[str, dict] = {}
    for release in latest_fw_result.scalars():
        latest_by_model.setdefault(
            release.model,
            {
                "id": release.id,
                "model": release.model,
                "version": release.version,
                "created_at": release.created_at,
            },
        )

    deployment_total = await session.scalar(select(func.count(Deployment.id))) or 0
    deployment_running = (
        await session.scalar(
            select(func.count(Deployment.id)).where(
                Deployment.status.in_(
                    [DeploymentStatus.PENDING.value, DeploymentStatus.RUNNING.value]
                )
            )
        )
        or 0
    )
    deployment_success_24h = (
        await session.scalar(
            select(func.count(Deployment.id)).where(
                Deployment.status.in_(
                    [DeploymentStatus.SUCCESS.value, DeploymentStatus.PARTIAL.value]
                ),
                Deployment.completed_at >= since,
            )
        )
        or 0
    )
    deployment_failed_24h = (
        await session.scalar(
            select(func.count(Deployment.id)).where(
                Deployment.status == DeploymentStatus.FAILED.value,
                Deployment.completed_at >= since,
            )
        )
        or 0
    )

    task_pending = (
        await session.scalar(
            select(func.count(UpgradeTask.id)).where(UpgradeTask.status == TaskStatus.PENDING.value)
        )
        or 0
    )
    task_in_progress = (
        await session.scalar(
            select(func.count(UpgradeTask.id)).where(UpgradeTask.status.in_(ACTIVE_VALUES))
        )
        or 0
    )
    task_success_24h = (
        await session.scalar(
            select(func.count(UpgradeTask.id)).where(
                UpgradeTask.status == TaskStatus.SUCCESS.value,
                UpgradeTask.completed_at >= since,
            )
        )
        or 0
    )
    task_failed_24h = (
        await session.scalar(
            select(func.count(UpgradeTask.id)).where(
                UpgradeTask.status == TaskStatus.FAILED.value,
                UpgradeTask.completed_at >= since,
            )
        )
        or 0
    )

    events_result = await session.execute(
        select(DeviceEvent).order_by(DeviceEvent.created_at.desc()).limit(10)
    )
    events = list(events_result.scalars())
    device_ids = {item.device_id for item in events}
    device_names: dict[str, str] = {}
    if device_ids:
        names_result = await session.execute(
            select(Device.id, Device.name).where(Device.id.in_(device_ids))
        )
        device_names = {row[0]: row[1] for row in names_result.all()}

    return {
        "generated_at": now,
        "system": {
            "mqtt_connected": mqtt_connected,
            "db_ok": True,
            "version": settings.app_version,
            "uptime_s": uptime_s,
            "server_time": now,
        },
        "devices": {
            "total": total_devices,
            "online": online_devices,
            "offline": total_devices - online_devices,
            "by_model": by_model,
            "firmware_versions": firmware_versions,
        },
        "firmwares": {
            "total": firmware_total,
            "latest": list(latest_by_model.values()),
        },
        "deployments": {
            "total": deployment_total,
            "running": deployment_running,
            "success_24h": deployment_success_24h,
            "failed_24h": deployment_failed_24h,
        },
        "tasks": {
            "pending": task_pending,
            "in_progress": task_in_progress,
            "success_24h": task_success_24h,
            "failed_24h": task_failed_24h,
        },
        "recent_events": [
            {
                "id": event.id,
                "device_id": event.device_id,
                "type": event.type,
                "message": event.message,
                "meta": event.meta,
                "created_at": event.created_at,
                "device_name": device_names.get(event.device_id),
            }
            for event in events
        ],
    }
