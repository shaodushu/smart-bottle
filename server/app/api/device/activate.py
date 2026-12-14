from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, get_settings_dep
from app.core.config import Settings
from app.schemas.provisioning import ActivationIn, ActivationOut
from app.services.provisioning_service import activate_device

router = APIRouter(prefix="/api/v1/device", tags=["device"])


@router.post("/activate", response_model=ActivationOut)
async def activate(
    payload: ActivationIn,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> ActivationOut:
    device = await activate_device(
        session,
        settings,
        device_id=payload.device_id,
        activation_token=payload.activation_token,
        fw_version=payload.fw_version,
        model=payload.model,
    )
    return ActivationOut(device_id=device.id, status=device.status)
