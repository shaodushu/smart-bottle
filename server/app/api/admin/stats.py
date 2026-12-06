from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, require_admin
from app.core.time import utcnow
from app.schemas.stats import StatsOut
from app.services.stats_service import build_stats

router = APIRouter(
    prefix="/api/v1/admin",
    tags=["admin-stats"],
    dependencies=[Depends(require_admin)],
)


@router.get("/stats", response_model=StatsOut)
async def stats(
    request: Request,
    session: AsyncSession = Depends(get_session),
) -> StatsOut:
    mqtt = getattr(request.app.state, "mqtt", None)
    started_at = getattr(request.app.state, "started_at", utcnow())
    data = await build_stats(
        session,
        request.app.state.settings,
        mqtt_connected=bool(mqtt.is_connected) if mqtt is not None else False,
        uptime_s=max(0, int((utcnow() - started_at).total_seconds())),
    )
    return StatsOut(**data)


@router.get("/system/status")
async def system_status(request: Request) -> dict:
    mqtt = getattr(request.app.state, "mqtt", None)
    started_at = getattr(request.app.state, "started_at", utcnow())
    return {
        "mqtt_connected": bool(mqtt.is_connected) if mqtt is not None else False,
        "db_ok": True,
        "version": request.app.state.settings.app_version,
        "uptime_s": max(0, int((utcnow() - started_at).total_seconds())),
        "server_time": utcnow().isoformat(),
    }

