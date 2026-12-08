from __future__ import annotations

from fastapi import APIRouter, Depends, Query
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, get_settings_dep, require_admin
from app.core.config import Settings
from app.db.models import AuditLog, Device, DeviceEvent
from app.schemas.common import Page
from app.schemas.event import AuditOut, EventOut

router = APIRouter(
    prefix="/api/v1/admin",
    tags=["admin-events"],
    dependencies=[Depends(require_admin)],
)


@router.get("/events", response_model=Page[EventOut])
async def list_events(
    type: str | None = None,
    device_id: str | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=30, ge=1, le=200),
    session: AsyncSession = Depends(get_session),
) -> Page[EventOut]:
    conditions = []
    if type:
        conditions.append(DeviceEvent.type == type)
    if device_id:
        conditions.append(DeviceEvent.device_id == device_id)
    total = await session.scalar(select(func.count(DeviceEvent.id)).where(*conditions)) or 0
    result = await session.execute(
        select(DeviceEvent)
        .where(*conditions)
        .order_by(DeviceEvent.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    events = list(result.scalars())
    names: dict[str, str] = {}
    if events:
        name_result = await session.execute(
            select(Device.id, Device.name).where(Device.id.in_({item.device_id for item in events}))
        )
        names = {row[0]: row[1] for row in name_result.all()}
    items = [
        EventOut.model_validate(item).model_copy(update={"device_name": names.get(item.device_id)})
        for item in events
    ]
    return Page(items=items, total=total, page=page, page_size=page_size)


@router.get("/audit-logs", response_model=Page[AuditOut])
async def list_audit_logs(
    action: str | None = None,
    actor: str | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=30, ge=1, le=200),
    session: AsyncSession = Depends(get_session),
) -> Page[AuditOut]:
    conditions = []
    if action:
        conditions.append(AuditLog.action == action)
    if actor:
        conditions.append(AuditLog.actor_username == actor)
    total = await session.scalar(select(func.count(AuditLog.id)).where(*conditions)) or 0
    result = await session.execute(
        select(AuditLog)
        .where(*conditions)
        .order_by(AuditLog.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    return Page(
        items=[AuditOut.model_validate(item) for item in result.scalars()],
        total=total,
        page=page,
        page_size=page_size,
    )


@router.get("/device-onboarding")
async def device_onboarding(settings: Settings = Depends(get_settings_dep)) -> dict:
    prefix = f"{settings.mqtt_topic_prefix}/<device_id>"
    return {
        "mqtt_host": settings.mqtt_public_host,
        "mqtt_port": settings.mqtt_public_port,
        "mqtt_ws_url": settings.mqtt_ws_public_url,
        "mqtt_ws_path": "/mqtt",
        "mqtt_username": settings.mqtt_device_username,
        "topic_prefix": prefix,
        "topics": {
            "status": f"{prefix}/status",
            "heartbeat": f"{prefix}/heartbeat",
            "hello": f"{prefix}/hello",
            "ota_check": f"{prefix}/ota/check",
            "ota_command": f"{prefix}/ota/command",
            "ota_progress": f"{prefix}/ota/progress",
            "ota_result": f"{prefix}/ota/result",
        },
        "simulator_command": (
            "uv run sb-sim run --device-id <device_id> --model desk-dock-s3 "
            f"--firmware 1.0.0 --mqtt-host {settings.mqtt_public_host} "
            f"--mqtt-port {settings.mqtt_public_port} "
            "--mqtt-username device"
        ),
        "app_api_base": f"{settings.public_base_url.rstrip('/')}/api/v1/app",
        "app_mqtt_ws_url": settings.mqtt_ws_public_url,
        "app_auth": "邮箱 + 密码登录换取用户 Bearer token；MQTT 使用每用户独立凭证",
        "app_state_topic": "smartbottle/v1/app/u/<user_id>/<device_id>/state",
        "app_bind_required": True,
    }
