from __future__ import annotations

from fastapi import APIRouter, Depends, Query
from fastapi.responses import FileResponse
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, get_settings_dep
from app.core.config import Settings
from app.services.firmware_service import resolve_signed_download

router = APIRouter(prefix="/api/v1/device", tags=["device"])


@router.api_route("/firmware/{release_id}/download", methods=["GET", "HEAD"])
async def download_firmware(
    release_id: str,
    token: str = Query(...),
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
):
    release, path = await resolve_signed_download(
        session,
        release_id=release_id,
        token=token,
        settings=settings,
    )
    release.download_count += 1
    await session.commit()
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
