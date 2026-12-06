from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_session, require_admin, require_csrf
from app.core.time import utcnow
from app.db.models import Deployment, Device, DeviceEvent, DeviceHeartbeat, UpgradeTask
from app.schemas.common import Page
from app.schemas.device import (
    ActiveTaskOut,
    DeviceDetailOut,
    DeviceOut,
    DevicePatch,
    HeartbeatOut,
    TaskBriefOut,
)
from app.services.audit_service import add_audit
from app.services.deployment_service import active_tasks_for_devices

router = APIRouter(
    prefix="/api/v1/admin/devices",
    tags=["admin-devices"],
    dependencies=[Depends(require_admin)],
)


def _seconds_ago(value) -> int | None:
    if value is None:
        return None
    return max(0, int((utcnow() - value).total_seconds()))


async def _device_out(
    session: AsyncSession,
    device: Device,
    active_task: UpgradeTask | None = None,
) -> DeviceOut:
    base = DeviceOut.model_validate(device)
    active_out = None
    if active_task is not None:
        deployment = await session.get(Deployment, active_task.deployment_id)
        active_out = ActiveTaskOut(
            id=active_task.id,
            deployment_id=active_task.deployment_id,
            deployment_name=deployment.name if deployment else "",
            status=active_task.status,
            progress=active_task.progress,
            attempt=active_task.attempt,
            to_version=active_task.to_version,
        )
    return base.model_copy(
        update={
            "last_seen_seconds_ago": _seconds_ago(device.last_seen_at),
            "active_task": active_out,
        }
    )


@router.get("", response_model=Page[DeviceOut])
async def list_devices(
    q: str | None = None,
    online: bool | None = None,
    model: str | None = None,
    fw_version: str | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    sort: str = "last_seen_at",
    order: str = "desc",
    session: AsyncSession = Depends(get_session),
) -> Page[DeviceOut]:
    conditions = []
    if q:
        like = f"%{q.strip()}%"
        conditions.append(or_(Device.id.ilike(like), Device.name.ilike(like)))
    if online is not None:
        conditions.append(Device.online.is_(online))
    if model:
        conditions.append(Device.model == model)
    if fw_version:
        conditions.append(Device.fw_version == fw_version)

    total = await session.scalar(select(func.count(Device.id)).where(*conditions)) or 0
    sort_columns = {
        "last_seen_at": Device.last_seen_at,
        "created_at": Device.created_at,
        "name": Device.name,
        "id": Device.id,
        "fw_version": Device.fw_version,
        "online": Device.online,
    }
    sort_column = sort_columns.get(sort)
    if sort_column is None:
        raise HTTPException(status_code=422, detail="不支持的排序字段")
    order_by = sort_column.asc() if order == "asc" else sort_column.desc()
    result = await session.execute(
        select(Device)
        .where(*conditions)
        .order_by(order_by)
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    devices = list(result.scalars())
    active = await active_tasks_for_devices(session, [item.id for item in devices])
    items = [await _device_out(session, item, active.get(item.id)) for item in devices]
    return Page(items=items, total=total, page=page, page_size=page_size)


@router.get("/{device_id}", response_model=DeviceDetailOut)
async def get_device(
    device_id: str,
    session: AsyncSession = Depends(get_session),
) -> DeviceDetailOut:
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")

    active = await active_tasks_for_devices(session, [device.id])
    base = await _device_out(session, device, active.get(device.id))

    heartbeats_result = await session.execute(
        select(DeviceHeartbeat)
        .where(DeviceHeartbeat.device_id == device.id)
        .order_by(DeviceHeartbeat.received_at.desc())
        .limit(60)
    )
    tasks_result = await session.execute(
        select(UpgradeTask)
        .where(UpgradeTask.device_id == device.id)
        .order_by(UpgradeTask.created_at.desc())
        .limit(5)
    )
    events_result = await session.execute(
        select(DeviceEvent)
        .where(DeviceEvent.device_id == device.id)
        .order_by(DeviceEvent.created_at.desc())
        .limit(20)
    )
    events = [
        {
            "id": event.id,
            "type": event.type,
            "message": event.message,
            "meta": event.meta,
            "created_at": event.created_at,
        }
        for event in events_result.scalars()
    ]
    return DeviceDetailOut(
        **base.model_dump(),
        heartbeats=[HeartbeatOut.model_validate(item) for item in heartbeats_result.scalars()],
        recent_tasks=[TaskBriefOut.model_validate(item) for item in tasks_result.scalars()],
        recent_events=events,
    )


@router.patch("/{device_id}", response_model=DeviceOut)
async def patch_device(
    device_id: str,
    payload: DevicePatch,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> DeviceOut:
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    changes = payload.model_dump(exclude_unset=True)
    if not changes:
        return await _device_out(session, device)
    if "name" in changes and changes["name"]:
        device.name = changes["name"]
    if "notes" in changes:
        device.notes = changes["notes"]
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="device_update",
        target_type="device",
        target_id=device.id,
        detail=changes,
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )
    await session.commit()
    active = await active_tasks_for_devices(session, [device.id])
    return await _device_out(session, device, active.get(device.id))


@router.get("/{device_id}/heartbeats", response_model=list[HeartbeatOut])
async def list_heartbeats(
    device_id: str,
    limit: int = Query(default=60, ge=1, le=200),
    session: AsyncSession = Depends(get_session),
) -> list[HeartbeatOut]:
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    result = await session.execute(
        select(DeviceHeartbeat)
        .where(DeviceHeartbeat.device_id == device_id)
        .order_by(DeviceHeartbeat.received_at.desc())
        .limit(limit)
    )
    return [HeartbeatOut.model_validate(item) for item in result.scalars()]


@router.get("/{device_id}/tasks", response_model=Page[TaskBriefOut])
async def list_device_tasks(
    device_id: str,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    session: AsyncSession = Depends(get_session),
) -> Page[TaskBriefOut]:
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    total = (
        await session.scalar(
            select(func.count(UpgradeTask.id)).where(UpgradeTask.device_id == device_id)
        )
        or 0
    )
    result = await session.execute(
        select(UpgradeTask)
        .where(UpgradeTask.device_id == device_id)
        .order_by(UpgradeTask.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    return Page(
        items=[TaskBriefOut.model_validate(item) for item in result.scalars()],
        total=total,
        page=page,
        page_size=page_size,
    )
