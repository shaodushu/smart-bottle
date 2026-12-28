from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_session, get_settings_dep, require_admin, require_csrf
from app.core.config import Settings
from app.core.time import utcnow
from app.db.models import (
    AppUser,
    Deployment,
    Device,
    DeviceEvent,
    DeviceHeartbeat,
    DrinkEvent,
    PostureRecord,
    ReminderEvent,
    UpgradeTask,
    UserDevice,
    WaterReading,
)
from app.schemas.common import Page
from app.schemas.device import (
    ActiveTaskOut,
    ActivityItemOut,
    BindCodeOut,
    DeviceBusinessOut,
    DeviceDetailOut,
    DeviceOut,
    DeviceOwnerOut,
    DevicePatch,
    HeartbeatOut,
    TaskBriefOut,
)
from app.schemas.provisioning import ClaimCodeResendIn
from app.services.app_service import today_bounds_utc
from app.services.audit_service import add_audit
from app.services.auth_service import normalize_email
from app.services.binding_service import rotate_bind_code
from app.services.deployment_service import active_tasks_for_devices
from app.services.device_service import is_camera_device, normalize_device_id
from app.services.provisioning_service import request_claim_code, revoke_device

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
    linked_main_device_id = None
    if is_camera_device(device):
        linked_main_device_id = await session.scalar(
            select(Device.id)
            .where(Device.camera_device_id == device.id)
            .order_by(Device.id)
            .limit(1)
        )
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
            "linked_main_device_id": linked_main_device_id,
        }
    )


async def _business_summary(
    session: AsyncSession,
    device: Device,
    settings: Settings,
) -> tuple[DeviceBusinessOut, list[ActivityItemOut]]:
    now = utcnow()
    offset = settings.app_timezone_offset_minutes
    start, end = today_bounds_utc(now, offset)

    drink_rows = list(
        (
            await session.execute(
                select(DrinkEvent)
                .where(
                    DrinkEvent.device_id == device.id,
                    DrinkEvent.occurred_at >= start,
                    DrinkEvent.occurred_at < end,
                )
                .order_by(DrinkEvent.occurred_at.desc())
            )
        ).scalars()
    )
    posture_rows = list(
        (
            await session.execute(
                select(PostureRecord)
                .where(
                    PostureRecord.device_id == device.id,
                    PostureRecord.occurred_at >= start,
                    PostureRecord.occurred_at < end,
                )
                .order_by(PostureRecord.occurred_at.desc())
            )
        ).scalars()
    )
    reminder_rows = list(
        (
            await session.execute(
                select(ReminderEvent)
                .where(
                    ReminderEvent.device_id == device.id,
                    ReminderEvent.occurred_at >= start,
                    ReminderEvent.occurred_at < end,
                )
                .order_by(ReminderEvent.occurred_at.desc())
            )
        ).scalars()
    )
    last_water = (
        await session.execute(
            select(WaterReading)
            .where(WaterReading.device_id == device.id)
            .order_by(WaterReading.occurred_at.desc())
            .limit(1)
        )
    ).scalars().first()

    drank = [row for row in drink_rows if row.kind == "drank"]
    reliable_upright = [
        row for row in posture_rows if row.kind == "upright" and row.confidence >= 0.6
    ]
    seen_reminders: set[str] = set()
    reminder_count = 0
    for row in reminder_rows:
        if row.action == "skipped":
            continue
        key = row.request_id or (
            f"event:{row.event_id}" if row.event_id else f"id:{row.id}"
        )
        if key in seen_reminders:
            continue
        seen_reminders.add(key)
        reminder_count += 1

    business = DeviceBusinessOut(
        drink_count_today=len(drank),
        drink_ml_today=sum(row.amount_ml for row in drank),
        posture_checks_today=len(posture_rows),
        posture_upright_today=len(reliable_upright),
        posture_avg_score_today=(
            round(sum(row.score for row in posture_rows) / len(posture_rows))
            if posture_rows
            else 0
        ),
        reminder_count_today=reminder_count,
        last_reminder_at=reminder_rows[0].occurred_at if reminder_rows else None,
        last_reminder_scene=reminder_rows[0].scene if reminder_rows else None,
        last_water_ppm=last_water.ppm if last_water else device.tds_ppm,
        last_water_at=last_water.occurred_at if last_water else None,
        last_drink_at=drank[0].occurred_at if drank else None,
        last_posture_at=posture_rows[0].occurred_at if posture_rows else None,
    )

    activity: list[ActivityItemOut] = []
    for row in drink_rows[:10]:
        labels = {
            "drank": f"喝水 {row.amount_ml} ml",
            "missed": "拿起没喝到",
            "refill": "加水",
            "away": f"离开 {row.away_minutes} 分钟",
        }
        activity.append(
            ActivityItemOut(
                kind="drink",
                at=row.occurred_at,
                title=labels.get(row.kind, row.kind),
            )
        )
    for row in posture_rows[:10]:
        label = "坐姿良好" if (row.kind == "upright" and row.score >= 80) else "不够直"
        activity.append(
            ActivityItemOut(
                kind="posture",
                at=row.occurred_at,
                title=f"坐姿 {label} · {row.score} 分",
                detail=f"可信度 {row.confidence:.2f}",
            )
        )
    for row in reminder_rows[:10]:
        activity.append(
            ActivityItemOut(
                kind="reminder",
                at=row.occurred_at,
                title=f"提醒 · {'喝水' if row.scene == 'drink' else '坐姿'}",
                detail=row.reason or row.action,
            )
        )
    water_recent = list(
        (
            await session.execute(
                select(WaterReading)
                .where(WaterReading.device_id == device.id)
                .order_by(WaterReading.occurred_at.desc())
                .limit(10)
            )
        ).scalars()
    )
    for row in water_recent:
        activity.append(
            ActivityItemOut(
                kind="water",
                at=row.occurred_at,
                title=f"水质 {row.ppm} ppm",
                detail=row.source,
            )
        )
    activity.sort(key=lambda item: item.at, reverse=True)
    return business, activity[:20]


@router.get("", response_model=Page[DeviceOut])
async def list_devices(
    q: str | None = None,
    online: bool | None = None,
    model: str | None = None,
    fw_version: str | None = None,
    status: str | None = None,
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
        conditions.append(
            or_(Device.model == model, Device.hardware_model == model)
        )
    if fw_version:
        conditions.append(Device.fw_version == fw_version)
    if status:
        conditions.append(Device.status == status)

    total = await session.scalar(select(func.count(Device.id)).where(*conditions)) or 0
    sort_columns = {
        "last_seen_at": Device.last_seen_at,
        "created_at": Device.created_at,
        "name": Device.name,
        "id": Device.id,
        "fw_version": Device.fw_version,
        "online": Device.online,
        "status": Device.status,
        "hardware_model": Device.hardware_model,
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
    settings: Settings = Depends(get_settings_dep),
) -> DeviceDetailOut:
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")

    active = await active_tasks_for_devices(session, [device.id])
    base = await _device_out(session, device, active.get(device.id))
    camera_out = None
    if device.camera_device_id:
        linked_camera = await session.get(Device, device.camera_device_id)
        if linked_camera is not None:
            camera_out = await _device_out(session, linked_camera)
    business, activity = await _business_summary(session, device, settings)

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
    owner_row = (
        await session.execute(
            select(AppUser, UserDevice)
            .join(UserDevice, UserDevice.user_id == AppUser.id)
            .where(UserDevice.device_id == device.id)
        )
    ).first()
    owner = (
        DeviceOwnerOut(
            id=owner_row[0].id,
            email=owner_row[0].email,
            display_name=owner_row[0].display_name,
            bound_at=owner_row[1].bound_at,
        )
        if owner_row is not None
        else None
    )
    return DeviceDetailOut(
        **base.model_dump(),
        camera=camera_out,
        heartbeats=[HeartbeatOut.model_validate(item) for item in heartbeats_result.scalars()],
        recent_tasks=[TaskBriefOut.model_validate(item) for item in tasks_result.scalars()],
        recent_events=events,
        business=business,
        recent_activity=activity,
        owner=owner,
        bind_code=device.bind_code,
        bind_code_set_at=device.bind_code_set_at,
    )


@router.post("/{device_id}/bind-code", response_model=BindCodeOut)
async def rotate_device_bind_code(
    device_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> BindCodeOut:
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    code = await rotate_bind_code(session, device)
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="device_bind_code_rotated",
        target_type="device",
        target_id=device.id,
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )
    await session.commit()
    return BindCodeOut(bind_code=code, created_at=device.bind_code_set_at)


@router.post("/{device_id}/claim-code/resend")
async def resend_device_claim_code(
    device_id: str,
    payload: ClaimCodeResendIn,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> dict:
    device = await session.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="设备不存在")
    if not device.claim_required:
        raise HTTPException(status_code=409, detail="该设备未启用邮件认领码流程")
    owner = await session.scalar(
        select(UserDevice.user_id).where(UserDevice.device_id == device.id)
    )
    if owner is not None:
        raise HTTPException(status_code=409, detail="设备已被绑定，无需认领码")
    email = normalize_email(payload.email)
    await request_claim_code(
        session,
        settings,
        device_id=device.id,
        user_email=email,
        user_id=auth.user.id,
        skip_owner_check=True,
    )
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="device_claim_code_resent",
        target_type="device",
        target_id=device.id,
        detail={"email": email},
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )
    await session.commit()
    return {"ok": True, "message": "认领码已发送到指定邮箱"}


@router.post("/{device_id}/revoke")
async def revoke(
    device_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> dict:
    device = await revoke_device(session, settings, device_id=device_id)
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="device_revoked",
        target_type="device",
        target_id=device.id,
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )
    await session.commit()
    return {"device_id": device.id, "status": device.status}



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
    if "camera_device_id" in changes:
        raw_camera_id = changes.pop("camera_device_id")
        if raw_camera_id is None or not str(raw_camera_id).strip():
            if is_camera_device(device):
                raise HTTPException(
                    status_code=422, detail="摄像头设备不能关联其他摄像头"
                )
            device.camera_device_id = None
            changes["camera_device_id"] = None
        else:
            if is_camera_device(device):
                raise HTTPException(
                    status_code=422, detail="摄像头设备不能关联其他摄像头"
                )
            camera_id = normalize_device_id(str(raw_camera_id))
            if camera_id == device.id:
                raise HTTPException(status_code=422, detail="不能把设备关联为自身的摄像头")
            camera = await session.get(Device, camera_id)
            if camera is None:
                raise HTTPException(status_code=404, detail="关联的摄像头设备不存在")
            if not is_camera_device(camera):
                raise HTTPException(status_code=422, detail="只能关联 camera-v1 独立摄像头")
            occupied_by = await session.scalar(
                select(Device.id)
                .where(
                    Device.camera_device_id == camera.id,
                    Device.id != device.id,
                )
                .order_by(Device.id)
                .limit(1)
            )
            if occupied_by is not None:
                raise HTTPException(
                    status_code=409, detail=f"该摄像头已关联到设备 {occupied_by}，请先解绑"
                )
            device.camera_device_id = camera.id
            changes["camera_device_id"] = camera.id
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
