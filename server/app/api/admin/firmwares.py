from __future__ import annotations

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, Request, UploadFile
from fastapi.responses import FileResponse
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_session, get_settings_dep, require_admin, require_csrf
from app.core.config import Settings
from app.db.models import AdminUser, Deployment, FirmwareRelease
from app.schemas.common import Page
from app.schemas.firmware import FirmwareOut
from app.services.audit_service import add_audit
from app.services.firmware_service import delete_firmware, file_for_release, save_firmware

router = APIRouter(
    prefix="/api/v1/admin/firmwares",
    tags=["admin-firmwares"],
    dependencies=[Depends(require_admin)],
)


async def _release_out(
    session: AsyncSession,
    release: FirmwareRelease,
    deployment_count: int,
) -> FirmwareOut:
    data = FirmwareOut.model_validate(release)
    uploaded_by = None
    if release.uploaded_by_id:
        user = await session.get(AdminUser, release.uploaded_by_id)
        uploaded_by = user.username if user else None
    return data.model_copy(
        update={"uploaded_by": uploaded_by, "deployment_count": deployment_count}
    )


@router.get("", response_model=Page[FirmwareOut])
async def list_firmwares(
    model: str | None = None,
    q: str | None = None,
    include_deleted: bool = False,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    session: AsyncSession = Depends(get_session),
) -> Page[FirmwareOut]:
    conditions = []
    if not include_deleted:
        conditions.append(FirmwareRelease.deleted_at.is_(None))
    if model:
        conditions.append(FirmwareRelease.model == model)
    if q:
        like = f"%{q.strip()}%"
        conditions.append(
            or_(
                FirmwareRelease.version.ilike(like),
                FirmwareRelease.original_filename.ilike(like),
            )
        )
    total = await session.scalar(select(func.count(FirmwareRelease.id)).where(*conditions)) or 0
    result = await session.execute(
        select(FirmwareRelease)
        .where(*conditions)
        .order_by(FirmwareRelease.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    releases = list(result.scalars())
    counts: dict[str, int] = {}
    if releases:
        count_result = await session.execute(
            select(Deployment.firmware_id, func.count(Deployment.id))
            .where(Deployment.firmware_id.in_([item.id for item in releases]))
            .group_by(Deployment.firmware_id)
        )
        counts = {row[0]: row[1] for row in count_result.all()}
    items = [await _release_out(session, item, counts.get(item.id, 0)) for item in releases]
    return Page(items=items, total=total, page=page, page_size=page_size)


@router.post("", response_model=FirmwareOut, status_code=201)
async def upload_firmware(
    request: Request,
    file: UploadFile = File(...),
    model: str = Form(...),
    version: str = Form(...),
    notes: str | None = Form(default=None),
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> FirmwareOut:
    release = await save_firmware(
        session,
        upload=file,
        model=model,
        version=version,
        notes=notes,
        uploaded_by_id=auth.user.id,
        settings=settings,
    )
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="firmware_upload",
        target_type="firmware",
        target_id=release.id,
        detail={"model": release.model, "version": release.version, "sha256": release.sha256},
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )
    await session.commit()
    return await _release_out(session, release, 0)


@router.get("/{firmware_id}", response_model=FirmwareOut)
async def get_firmware(
    firmware_id: str,
    session: AsyncSession = Depends(get_session),
) -> FirmwareOut:
    release = await session.get(FirmwareRelease, firmware_id)
    if release is None:
        raise HTTPException(status_code=404, detail="固件不存在")
    deployment_count = (
        await session.scalar(
            select(func.count(Deployment.id)).where(Deployment.firmware_id == firmware_id)
        )
        or 0
    )
    return await _release_out(session, release, deployment_count)


@router.get("/{firmware_id}/download")
async def download_firmware(
    firmware_id: str,
    settings: Settings = Depends(get_settings_dep),
    session: AsyncSession = Depends(get_session),
):
    release = await session.get(FirmwareRelease, firmware_id)
    if release is None:
        raise HTTPException(status_code=404, detail="固件不存在")
    path = file_for_release(settings, release)
    if not path.is_file():
        raise HTTPException(status_code=404, detail="固件文件缺失")
    return FileResponse(
        path,
        media_type="application/octet-stream",
        filename=release.original_filename,
        headers={
            "X-Firmware-SHA256": release.sha256,
            "ETag": f'"{release.sha256}"',
            "Cache-Control": "no-store",
        },
    )


@router.delete("/{firmware_id}", status_code=204)
async def remove_firmware(
    firmware_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
):
    release = await session.get(FirmwareRelease, firmware_id)
    if release is None:
        raise HTTPException(status_code=404, detail="固件不存在")
    await delete_firmware(session, release)
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action="firmware_delete",
        target_type="firmware",
        target_id=release.id,
        detail={"model": release.model, "version": release.version},
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )
    await session.commit()
    return None
