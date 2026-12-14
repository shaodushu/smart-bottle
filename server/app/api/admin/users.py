from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_session, require_admin, require_csrf
from app.core.constants import DeviceStatus
from app.core.time import utcnow
from app.db.models import AppSession, AppUser, Device, UserDevice
from app.schemas.common import Page
from app.services import auth_service
from app.services.audit_service import add_audit
from app.services.binding_service import rotate_bind_code

router = APIRouter(
    prefix="/api/v1/admin/users",
    tags=["admin-users"],
    dependencies=[Depends(require_admin)],
)


async def _devices_for(session: AsyncSession, user_id: str) -> list[dict]:
    rows = (
        await session.execute(
            select(Device)
            .join(UserDevice, UserDevice.device_id == Device.id)
            .where(UserDevice.user_id == user_id)
            .order_by(Device.name.asc())
        )
    ).scalars()
    return [
        {"id": device.id, "name": device.name, "online": device.online}
        for device in rows
    ]


async def _user_out(session: AsyncSession, user: AppUser) -> dict:
    devices = await _devices_for(session, user.id)
    return {
        "id": user.id,
        "email": user.email,
        "display_name": user.display_name,
        "is_active": user.is_active,
        "last_login_at": user.last_login_at,
        "created_at": user.created_at,
        "device_count": len(devices),
        "devices": devices,
    }


def _audit(
    session: AsyncSession,
    auth: AuthContext,
    request: Request,
    action: str,
    target_id: str,
    detail: dict | None = None,
) -> None:
    add_audit(
        session,
        actor_user_id=auth.user.id,
        actor_username=auth.user.username,
        action=action,
        target_type="app_user",
        target_id=target_id,
        detail=detail,
        ip_address=request.client.host if request.client else None,
        user_agent=request.headers.get("user-agent", "")[:256] or None,
    )


@router.get("")
async def list_users(
    q: str | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    session: AsyncSession = Depends(get_session),
) -> Page:
    conditions = []
    if q:
        pattern = f"%{q.strip().lower()}%"
        conditions.append(
            or_(
                func.lower(AppUser.email).like(pattern),
                func.lower(AppUser.display_name).like(pattern),
            )
        )
    total = await session.scalar(select(func.count(AppUser.id)).where(*conditions)) or 0
    rows = (
        await session.execute(
            select(AppUser)
            .where(*conditions)
            .order_by(AppUser.created_at.desc())
            .offset((page - 1) * page_size)
            .limit(page_size)
        )
    ).scalars()
    items = [await _user_out(session, user) for user in rows]
    return Page(items=items, total=total, page=page, page_size=page_size)


@router.get("/{user_id}")
async def get_user(
    user_id: str,
    session: AsyncSession = Depends(get_session),
) -> dict:
    user = await session.get(AppUser, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    data = await _user_out(session, user)
    bound = (
        await session.execute(
            select(Device, UserDevice)
            .join(UserDevice, UserDevice.device_id == Device.id)
            .where(UserDevice.user_id == user_id)
        )
    ).all()
    data["bindings"] = [
        {
            "device_id": device.id,
            "name": device.name,
            "online": device.online,
            "bound_at": binding.bound_at,
        }
        for device, binding in bound
    ]
    active_sessions = await session.scalar(
        select(func.count(AppSession.id)).where(
            AppSession.user_id == user_id,
            AppSession.revoked_at.is_(None),
            AppSession.expires_at > utcnow(),
        )
    )
    data["active_sessions"] = active_sessions or 0
    return data


@router.post("/{user_id}/disable")
async def disable_user(
    user_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> dict:
    user = await session.get(AppUser, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    user.is_active = False
    user.mqtt_epoch += 1
    user.updated_at = utcnow()
    await auth_service.revoke_all_sessions(session, user.id)
    _audit(session, auth, request, "app_user_disabled", user.id)
    await session.commit()
    await auth_service.sync_mqtt_user(auth.settings, user, disabled=True)
    return {"ok": True, "is_active": False}


@router.post("/{user_id}/enable")
async def enable_user(
    user_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> dict:
    user = await session.get(AppUser, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    user.is_active = True
    user.mqtt_epoch += 1
    user.updated_at = utcnow()
    _audit(session, auth, request, "app_user_enabled", user.id)
    await session.commit()
    await auth_service.sync_mqtt_user(auth.settings, user)
    return {"ok": True, "is_active": True}


@router.post("/{user_id}/sessions/revoke")
async def revoke_sessions(
    user_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> dict:
    user = await session.get(AppUser, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    await auth_service.revoke_all_sessions(session, user.id)
    _audit(session, auth, request, "app_user_sessions_revoked", user.id)
    await session.commit()
    return {"ok": True}


@router.post("/{user_id}/devices/{device_id}/unbind")
async def unbind_device(
    user_id: str,
    device_id: str,
    request: Request,
    auth: AuthContext = Depends(require_csrf),
    session: AsyncSession = Depends(get_session),
) -> dict:
    binding = await session.get(UserDevice, (user_id, device_id))
    device = await session.get(Device, device_id)
    if binding is None or device is None:
        raise HTTPException(status_code=404, detail="绑定关系不存在")
    await session.delete(binding)
    if device.claim_required:
        device.claim_code_hash = None
        device.claim_code_expires_at = None
        device.claim_code_sent_at = None
        device.claim_code_attempts = 0
        device.bind_code = None
        device.bind_code_set_at = None
    else:
        await rotate_bind_code(session, device)
    if device.status == DeviceStatus.BOUND.value:
        device.status = DeviceStatus.ACTIVE.value
    _audit(
        session,
        auth,
        request,
        "app_user_device_unbound",
        user_id,
        {"device_id": device_id},
    )
    await session.commit()

    publisher = getattr(request.app.state, "app_state_publisher", None)
    if publisher is not None:
        await publisher.clear(device_id, user_id=user_id)
    return {"ok": True}
