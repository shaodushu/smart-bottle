from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    AuthContext,
    get_session,
    get_settings_dep,
    require_admin,
    require_csrf,
)
from app.core.config import Settings
from app.db.models import ProvisioningTask
from app.schemas.provisioning import ProvisioningTaskCreate, ProvisioningTaskCreated
from app.services.audit_service import add_audit
from app.services.provisioning_service import create_task

router = APIRouter(
    prefix="/api/v1/admin/provisioning",
    tags=["admin-provisioning"],
    dependencies=[Depends(require_admin)],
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


@router.get("/tasks/{task_id}", response_model=dict)
async def get_provisioning_task(
    task_id: str,
    session: AsyncSession = Depends(get_session),
) -> dict:
    task = await session.get(ProvisioningTask, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="任务不存在")
    return {
        "task_id": task.id,
        "device_id": task.device_id,
        "model": task.model,
        "status": task.status,
        "result": task.result,
        "fw_version": task.fw_version,
        "firmware_sha256": task.firmware_sha256,
        "station_id": task.station_id,
        "error": task.error,
        "created_at": task.created_at.isoformat(),
        "fetched_at": task.fetched_at.isoformat() if task.fetched_at else None,
        "flashed_at": task.flashed_at.isoformat() if task.flashed_at else None,
    }
