from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    AuthContext,
    get_session,
    get_settings_dep,
    require_admin,
    require_csrf,
)
from app.core.config import Settings
from app.core.constants import StationStatus
from app.core.time import utcnow
from app.db.models import AdminUser, Device, ProvisioningTask, Station
from app.schemas.common import Page
from app.schemas.provisioning import (
    ProvisioningTaskCreate,
    ProvisioningTaskCreated,
    ProvisioningTaskOut,
    StationOut,
)
from app.services.audit_service import add_audit
from app.services.provisioning_service import create_task

router = APIRouter(
    prefix="/api/v1/admin/provisioning",
    tags=["admin-provisioning"],
    dependencies=[Depends(require_admin)],
)


def _task_out(
    task: ProvisioningTask,
    device: Device | None = None,
    created_by: str | None = None,
) -> ProvisioningTaskOut:
    return ProvisioningTaskOut(
        task_id=task.id,
        device_id=task.device_id,
        device_name=device.name if device else None,
        device_status=device.status if device else None,
        model=task.model,
        status=task.status,
        result=task.result,
        fw_version=task.fw_version,
        firmware_sha256=task.firmware_sha256,
        station_id=task.station_id,
        error=task.error,
        created_by=created_by,
        created_at=task.created_at,
        fetched_at=task.fetched_at,
        flashed_at=task.flashed_at,
    )


@router.post("/tasks", response_model=ProvisioningTaskCreated, status_code=201)
async def create_provisioning_task(
    payload: ProvisioningTaskCreate,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
    auth: AuthContext = Depends(require_csrf),
) -> ProvisioningTaskCreated:
    task, device = await create_task(
        session,
        settings,
        device_id=payload.device_id,
        model=payload.model,
        name=payload.name,
        wifi_ssid=payload.wifi_ssid,
        wifi_pass=payload.wifi_pass,
        firmware_version=payload.firmware_version,
        rework=payload.rework,
        created_by_id=auth.user.id,
    )
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="provisioning_task_created",
        target_type="device",
        target_id=device.id,
        detail={"task_id": task.id, "model": task.model, "rework": payload.rework},
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )
    await session.commit()
    return ProvisioningTaskCreated(
        task_id=task.id,
        device_id=device.id,
        model=task.model,
        status=task.status,
        rework=payload.rework,
    )


@router.get("/tasks", response_model=Page[ProvisioningTaskOut])
async def list_provisioning_tasks(
    status: str | None = None,
    q: str | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    session: AsyncSession = Depends(get_session),
) -> Page[ProvisioningTaskOut]:
    conditions = []
    if status:
        conditions.append(ProvisioningTask.status == status)
    if q:
        like = f"%{q.strip()}%"
        conditions.append(
            or_(
                ProvisioningTask.id.ilike(like),
                ProvisioningTask.device_id.ilike(like),
            )
        )

    total = await session.scalar(
        select(func.count(ProvisioningTask.id)).where(*conditions)
    ) or 0
    rows = (
        await session.execute(
            select(ProvisioningTask, Device, AdminUser)
            .join(Device, Device.id == ProvisioningTask.device_id)
            .outerjoin(AdminUser, AdminUser.id == ProvisioningTask.created_by_id)
            .where(*conditions)
            .order_by(ProvisioningTask.created_at.desc(), ProvisioningTask.id.desc())
            .offset((page - 1) * page_size)
            .limit(page_size)
        )
    ).all()
    items = [
        _task_out(
            task,
            device,
            created_by=creator.username if creator else None,
        )
        for task, device, creator in rows
    ]
    return Page(items=items, total=total, page=page, page_size=page_size)


def _station_out(station: Station) -> StationOut:
    status = station.status
    if (
        status == StationStatus.PENDING.value
        and station.expires_at is not None
        and station.expires_at <= utcnow()
    ):
        status = StationStatus.EXPIRED.value
    return StationOut(
        station_id=station.id,
        name=station.name,
        status=status,
        user_code=station.user_code if status == StationStatus.PENDING.value else None,
        created_at=station.created_at,
        expires_at=station.expires_at,
        approved_at=station.approved_at,
        last_used_at=station.last_used_at,
        revoked_at=station.revoked_at,
    )


@router.get("/stations", response_model=list[StationOut])
async def list_stations(
    session: AsyncSession = Depends(get_session),
) -> list[StationOut]:
    now = utcnow()
    rows = (
        await session.execute(
            select(Station)
            .where(
                Station.status.in_(
                    [
                        StationStatus.PENDING.value,
                        StationStatus.ACTIVE.value,
                        StationStatus.REVOKED.value,
                    ]
                )
            )
            .order_by(Station.created_at.desc())
            .limit(100)
        )
    ).scalars().all()
    items: list[StationOut] = []
    for station in rows:
        if (
            station.status == StationStatus.PENDING.value
            and station.expires_at is not None
            and station.expires_at <= now
        ):
            continue
        items.append(_station_out(station))
    items.sort(
        key=lambda item: (
            0 if item.status == StationStatus.PENDING.value else 1,
            -item.created_at.timestamp(),
        )
    )
    return items


def _audit_station(
    session: AsyncSession,
    request: Request,
    auth: AuthContext,
    station: Station,
    action: str,
) -> None:
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action=action,
        target_type="station",
        target_id=station.id,
        detail={"name": station.name, "status": station.status},
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )


@router.post("/stations/{station_id}/approve", response_model=StationOut)
async def approve_station(
    station_id: str,
    request: Request,
    session: AsyncSession = Depends(get_session),
    auth: AuthContext = Depends(require_csrf),
) -> StationOut:
    station = await session.get(Station, station_id)
    if station is None:
        raise HTTPException(status_code=404, detail="配对请求不存在")
    if station.status != StationStatus.PENDING.value:
        raise HTTPException(status_code=409, detail="配对请求已处理")
    now = utcnow()
    if station.expires_at is not None and station.expires_at <= now:
        station.status = StationStatus.EXPIRED.value
        await session.commit()
        raise HTTPException(status_code=409, detail="配对请求已过期，请让工位重新发起")
    station.status = StationStatus.ACTIVE.value
    station.approved_at = now
    station.created_by_id = auth.user.id
    station.user_code = None
    _audit_station(session, request, auth, station, "station_approved")
    await session.commit()
    await session.refresh(station)
    return _station_out(station)


@router.post("/stations/{station_id}/deny", response_model=StationOut)
async def deny_station(
    station_id: str,
    request: Request,
    session: AsyncSession = Depends(get_session),
    auth: AuthContext = Depends(require_csrf),
) -> StationOut:
    station = await session.get(Station, station_id)
    if station is None:
        raise HTTPException(status_code=404, detail="配对请求不存在")
    if station.status != StationStatus.PENDING.value:
        raise HTTPException(status_code=409, detail="配对请求已处理")
    station.status = StationStatus.DENIED.value
    station.user_code = None
    _audit_station(session, request, auth, station, "station_denied")
    await session.commit()
    await session.refresh(station)
    return _station_out(station)


@router.post("/stations/{station_id}/revoke", response_model=StationOut)
async def revoke_station(
    station_id: str,
    request: Request,
    session: AsyncSession = Depends(get_session),
    auth: AuthContext = Depends(require_csrf),
) -> StationOut:
    station = await session.get(Station, station_id)
    if station is None:
        raise HTTPException(status_code=404, detail="工位不存在")
    if station.status not in (
        StationStatus.PENDING.value,
        StationStatus.ACTIVE.value,
    ):
        raise HTTPException(status_code=409, detail="工位当前状态不能吊销")
    station.status = StationStatus.REVOKED.value
    station.revoked_at = utcnow()
    station.user_code = None
    _audit_station(session, request, auth, station, "station_revoked")
    await session.commit()
    await session.refresh(station)
    return _station_out(station)


@router.get("/tasks/{task_id}", response_model=ProvisioningTaskOut)
async def get_provisioning_task(
    task_id: str,
    session: AsyncSession = Depends(get_session),
) -> ProvisioningTaskOut:
    task = await session.get(ProvisioningTask, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="任务不存在")
    device = await session.get(Device, task.device_id)
    creator = (
        await session.get(AdminUser, task.created_by_id)
        if task.created_by_id is not None
        else None
    )
    return _task_out(
        task,
        device,
        created_by=creator.username if creator else None,
    )
