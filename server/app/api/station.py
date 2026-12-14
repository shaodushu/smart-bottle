from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, require_station
from app.core.config import Settings
from app.schemas.provisioning import (
    StationIdentity,
    StationResultIn,
    StationResultOut,
    StationTaskOut,
)
from app.services.provisioning_service import fetch_task, report_result

router = APIRouter(prefix="/api/v1/station", tags=["station"])


@router.get("/provisioning/tasks/{task_id}", response_model=StationTaskOut)
async def get_provisioning_task(
    task_id: str,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_station),
) -> StationTaskOut:
    task, _device = await fetch_task(session, task_id)
    return StationTaskOut(
        task_id=task.id,
        status=task.status,
        identity=StationIdentity(
            device_id=task.device_id,
            model=task.model,
            mqtt_username=task.mqtt_username,
            mqtt_password=task.mqtt_password,
            mqtt_uri=settings.mqtt_ws_public_url,
            api_base=settings.public_base_url.rstrip("/"),
            activation_token=task.mqtt_password,
            wifi_ssid=task.wifi_ssid,
            wifi_pass=task.wifi_pass,
            firmware_version=task.firmware_version,
        ),
    )


@router.post(
    "/provisioning/tasks/{task_id}/result", response_model=StationResultOut
)
async def report_provisioning_result(
    task_id: str,
    payload: StationResultIn,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(require_station),
) -> StationResultOut:
    task, device = await report_result(
        session,
        settings,
        task_id=task_id,
        result=payload.result,
        station_id=payload.station_id,
        fw_version=payload.fw_version,
        firmware_sha256=payload.firmware_sha256,
        error=payload.error,
    )
    return StationResultOut(
        task_id=task.id, status=task.status, device_id=device.id
    )
