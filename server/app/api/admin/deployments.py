from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_session, require_admin, require_csrf
from app.db.models import Deployment, UpgradeTask
from app.schemas.common import Page
from app.schemas.deployment import (
    CancelResult,
    DeploymentCreate,
    DeploymentCreateResult,
    DeploymentDetailOut,
    DeploymentOut,
    RetryRequest,
    RetryResult,
    TaskOut,
)
from app.services.audit_service import add_audit
from app.services.deployment_service import (
    build_deployment_detail,
    build_deployment_out,
    build_task_out,
    cancel_deployment,
    create_deployment,
    retry_deployment,
)

router = APIRouter(
    prefix="/api/v1/admin/deployments",
    tags=["admin-deployments"],
    dependencies=[Depends(require_admin)],
)


def _wake(request: Request) -> None:
    dispatcher = getattr(request.app.state, "dispatcher", None)
    if dispatcher is not None:
        dispatcher.wake()


def _meta(request: Request, auth: AuthContext) -> dict:
    return {
        "actor_user_id": auth.user.id,
        "actor_username": auth.user.username,
        "ip_address": request.client.host if request.client else None,
        "user_agent": request.headers.get("user-agent", "")[:256] or None,
    }


@router.get("", response_model=Page[DeploymentOut])
async def list_deployments(
    status: str | None = None,
    firmware_id: str | None = None,
    q: str | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    session: AsyncSession = Depends(get_session),
) -> Page[DeploymentOut]:
    conditions = []
    if status:
        conditions.append(Deployment.status == status)
    if firmware_id:
        conditions.append(Deployment.firmware_id == firmware_id)
    if q:
        conditions.append(Deployment.name.ilike(f"%{q.strip()}%"))
    total = await session.scalar(select(func.count(Deployment.id)).where(*conditions)) or 0
    result = await session.execute(
        select(Deployment)
        .where(*conditions)
        .order_by(Deployment.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    items = [await build_deployment_out(session, item) for item in result.scalars()]
    return Page(items=items, total=total, page=page, page_size=page_size)


@router.post("", response_model=DeploymentCreateResult, status_code=201)
async def create(
    payload: DeploymentCreate,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> DeploymentCreateResult:
    deployment, skipped = await create_deployment(
        session,
        firmware_id=payload.firmware_id,
        name=payload.name,
        target_type=payload.target_type,
        device_ids=payload.device_ids,
        online_only=payload.online_only,
        exclude_current_version=payload.exclude_current_version,
        created_by_id=auth.user.id,
        settings=request.app.state.settings,
    )
    out = await build_deployment_out(session, deployment)
    add_audit(
        session,
        action="deployment_create",
        target_type="deployment",
        target_id=deployment.id,
        detail={
            "firmware_id": deployment.firmware_id,
            "target_type": deployment.target_type,
            "total": deployment.total_count,
            "skipped": skipped,
        },
        **_meta(request, auth),
    )
    await session.commit()
    _wake(request)
    return DeploymentCreateResult(deployment=out, skipped=skipped)


@router.get("/{deployment_id}", response_model=DeploymentDetailOut)
async def get_deployment(
    deployment_id: str,
    task_page: int = Query(default=1, ge=1),
    task_page_size: int = Query(default=50, ge=1, le=200),
    session: AsyncSession = Depends(get_session),
) -> DeploymentDetailOut:
    deployment = await session.get(Deployment, deployment_id)
    if deployment is None:
        raise HTTPException(status_code=404, detail="升级任务不存在")
    result = await session.execute(
        select(UpgradeTask)
        .where(UpgradeTask.deployment_id == deployment_id)
        .order_by(UpgradeTask.created_at.asc())
        .offset((task_page - 1) * task_page_size)
        .limit(task_page_size)
    )
    return await build_deployment_detail(session, deployment, list(result.scalars()))


@router.get("/{deployment_id}/tasks", response_model=Page[TaskOut])
async def list_tasks(
    deployment_id: str,
    status: str | None = None,
    device_id: str | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=50, ge=1, le=200),
    session: AsyncSession = Depends(get_session),
) -> Page[TaskOut]:
    deployment = await session.get(Deployment, deployment_id)
    if deployment is None:
        raise HTTPException(status_code=404, detail="升级任务不存在")
    conditions = [UpgradeTask.deployment_id == deployment_id]
    if status:
        conditions.append(UpgradeTask.status == status)
    if device_id:
        conditions.append(UpgradeTask.device_id == device_id)
    total = await session.scalar(select(func.count(UpgradeTask.id)).where(*conditions)) or 0
    result = await session.execute(
        select(UpgradeTask)
        .where(*conditions)
        .order_by(UpgradeTask.created_at.asc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    tasks = [await build_task_out(session, item) for item in result.scalars()]
    return Page(items=tasks, total=total, page=page, page_size=page_size)


@router.post("/{deployment_id}/retry", response_model=RetryResult, status_code=202)
async def retry(
    deployment_id: str,
    payload: RetryRequest,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> RetryResult:
    deployment = await session.get(Deployment, deployment_id)
    if deployment is None:
        raise HTTPException(status_code=404, detail="升级任务不存在")
    retried, skipped = await retry_deployment(session, deployment, payload.device_ids)
    add_audit(
        session,
        action="deployment_retry",
        target_type="deployment",
        target_id=deployment.id,
        detail={"retried": retried, "skipped": skipped},
        **_meta(request, auth),
    )
    await session.commit()
    _wake(request)
    return RetryResult(retried=retried, skipped=skipped)


@router.post(
    "/{deployment_id}/tasks/{task_id}/retry",
    response_model=TaskOut,
    status_code=202,
)
async def retry_task(
    deployment_id: str,
    task_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> TaskOut:
    task = await session.get(UpgradeTask, task_id)
    if task is None or task.deployment_id != deployment_id:
        raise HTTPException(status_code=404, detail="升级任务不存在")
    if task.status not in {"failed", "cancelled"}:
        raise HTTPException(status_code=409, detail="只有失败或已取消的任务可以重试")
    deployment = await session.get(Deployment, deployment_id)
    if deployment is None:
        raise HTTPException(status_code=404, detail="升级任务不存在")
    await retry_deployment(session, deployment, [task.device_id])
    add_audit(
        session,
        action="task_retry",
        target_type="task",
        target_id=task.id,
        detail={"device_id": task.device_id},
        **_meta(request, auth),
    )
    await session.commit()
    _wake(request)
    refreshed = await session.get(UpgradeTask, task_id)
    return await build_task_out(session, refreshed)


@router.post("/{deployment_id}/cancel", response_model=CancelResult, status_code=202)
async def cancel(
    deployment_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> CancelResult:
    deployment = await session.get(Deployment, deployment_id)
    if deployment is None:
        raise HTTPException(status_code=404, detail="升级任务不存在")
    cancelled, applying, status = await cancel_deployment(session, deployment)
    add_audit(
        session,
        action="deployment_cancel",
        target_type="deployment",
        target_id=deployment.id,
        detail={"cancelled": cancelled, "applying": applying},
        **_meta(request, auth),
    )
    await session.commit()
    _wake(request)
    return CancelResult(cancelled=cancelled, applying=applying, status=status)
