from __future__ import annotations

import secrets
from datetime import timedelta

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, require_station
from app.core.config import Settings
from app.core.constants import StationStatus
from app.core.security import hash_station_token
from app.core.time import utcnow
from app.db.models import Station
from app.schemas.provisioning import (
    StationIdentity,
    StationPairPollIn,
    StationPairPollOut,
    StationPairStartIn,
    StationPairStartOut,
    StationResultIn,
    StationResultOut,
    StationTaskOut,
)
from app.services.provisioning_service import fetch_task, report_result

router = APIRouter(prefix="/api/v1/station", tags=["station"])

PAIRING_TTL_SECONDS = 600
PAIRING_MAX_PENDING = 20
PAIRING_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"


def _code_part() -> str:
    return "".join(secrets.choice(PAIRING_ALPHABET) for _ in range(4))


async def _new_user_code(session: AsyncSession) -> str:
    for _ in range(10):
        code = f"{_code_part()}-{_code_part()}"
        existing = await session.scalar(
            select(func.count(Station.id)).where(
                Station.user_code == code,
                Station.status == StationStatus.PENDING.value,
            )
        )
        if not existing:
            return code
    raise HTTPException(status_code=503, detail="配对码生成失败，请稍后重试")


@router.post("/pair/start", response_model=StationPairStartOut, status_code=201)
async def start_station_pairing(
    payload: StationPairStartIn,
    session: AsyncSession = Depends(get_session),
) -> StationPairStartOut:
    now = utcnow()
    pending = await session.scalar(
        select(func.count(Station.id)).where(
            Station.status == StationStatus.PENDING.value,
            Station.expires_at > now,
        )
    ) or 0
    if pending >= PAIRING_MAX_PENDING:
        raise HTTPException(status_code=429, detail="待确认的配对请求过多，请稍后再试")

    name = payload.station_name.strip()
    if not name:
        raise HTTPException(status_code=422, detail="工位名称不能为空")
    existing = await session.scalar(
        select(Station.id).where(Station.token_hash == payload.token_hash)
    )
    if existing is not None:
        raise HTTPException(status_code=409, detail="配对凭证已存在，请重新发起")

    device_code = secrets.token_urlsafe(24)
    station = Station(
        name=name[:128],
        token_hash=payload.token_hash,
        status=StationStatus.PENDING.value,
        user_code=await _new_user_code(session),
        device_code_hash=hash_station_token(device_code),
        expires_at=now + timedelta(seconds=PAIRING_TTL_SECONDS),
    )
    session.add(station)
    await session.commit()
    await session.refresh(station)
    return StationPairStartOut(
        pairing_id=station.id,
        user_code=str(station.user_code),
        device_code=device_code,
        expires_at=station.expires_at,
        poll_interval_seconds=2,
    )


@router.post("/pair/poll", response_model=StationPairPollOut)
async def poll_station_pairing(
    payload: StationPairPollIn,
    session: AsyncSession = Depends(get_session),
) -> StationPairPollOut:
    digest = hash_station_token(payload.device_code)
    station = await session.scalar(
        select(Station).where(Station.device_code_hash == digest)
    )
    if station is None:
        raise HTTPException(status_code=404, detail="配对请求不存在")
    now = utcnow()
    if (
        station.status == StationStatus.PENDING.value
        and station.expires_at is not None
        and station.expires_at <= now
    ):
        station.status = StationStatus.EXPIRED.value
        await session.commit()
        return StationPairPollOut(status=StationStatus.EXPIRED.value)
    if station.status == StationStatus.ACTIVE.value:
        return StationPairPollOut(status="approved", station_id=station.id)
    return StationPairPollOut(status=station.status)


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
