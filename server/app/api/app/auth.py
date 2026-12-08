from __future__ import annotations

import asyncio
import logging

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AppAuthContext, get_session, get_settings_dep, require_app_user
from app.core.config import Settings
from app.core.security import verify_password
from app.core.time import utcnow
from app.schemas.auth_app import (
    AuthOut,
    EmailCodeIn,
    EmailCodeOut,
    LoginIn,
    MqttCredentialsOutWrap,
    PasswordChangeIn,
    PasswordResetIn,
    ProfileUpdateIn,
    RegisterIn,
)
from app.services import auth_service
from app.services.email_service import send_code_email

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/v1/app/auth", tags=["app-auth"])


def _client_ip(request: Request) -> str | None:
    return request.client.host if request.client else None


async def _auth_out(
    session: AsyncSession,
    settings: Settings,
    user,
    app_session,
    token: str,
) -> AuthOut:
    await auth_service.sync_mqtt_user(settings, user)
    return AuthOut(
        token=token,
        expires_at=app_session.expires_at,
        user=user,
        mqtt=auth_service.mqtt_credentials(settings, user),
    )


@router.post("/email-code", response_model=EmailCodeOut)
async def request_email_code(
    payload: EmailCodeIn,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> EmailCodeOut:
    email = auth_service.normalize_email(payload.email)
    user = await auth_service.find_user_by_email(session, email)
    if payload.purpose == "register" and user is not None:
        raise HTTPException(status_code=409, detail="该邮箱已注册，请直接登录")
    code = await auth_service.issue_email_code(
        session, settings, email, payload.purpose, _client_ip(request)
    )
    if user is None and payload.purpose == "reset":
        # Never leak whether the account exists.
        return EmailCodeOut(expires_in_seconds=settings.email_code_ttl_seconds)
    await send_code_email(settings, email, code, payload.purpose)
    return EmailCodeOut(expires_in_seconds=settings.email_code_ttl_seconds)


@router.post("/register", response_model=AuthOut, status_code=201)
async def register(
    payload: RegisterIn,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AuthOut:
    email = auth_service.normalize_email(payload.email)
    ok = await auth_service.verify_email_code(
        session, settings, email, "register", payload.code
    )
    if not ok:
        await session.commit()
        raise HTTPException(status_code=422, detail="验证码无效或已过期")
    if await auth_service.find_user_by_email(session, email) is not None:
        await session.commit()
        raise HTTPException(status_code=409, detail="该邮箱已注册，请直接登录")
    user = await auth_service.create_user(
        session, email, payload.password, payload.display_name
    )
    app_session, token = await auth_service.create_session(
        session,
        settings,
        user,
        _client_ip(request),
        request.headers.get("user-agent"),
    )
    await session.commit()
    return await _auth_out(session, settings, user, app_session, token)


@router.post("/login", response_model=AuthOut)
async def login(
    payload: LoginIn,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> AuthOut:
    email = auth_service.normalize_email(payload.email)
    user = await auth_service.authenticate(session, settings, email, payload.password)
    app_session, token = await auth_service.create_session(
        session,
        settings,
        user,
        _client_ip(request),
        request.headers.get("user-agent"),
    )
    await session.commit()
    return await _auth_out(session, settings, user, app_session, token)


@router.post("/logout", status_code=204)
async def logout(
    auth: AppAuthContext = Depends(require_app_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    auth.session.revoked_at = utcnow()
    await session.commit()
    return Response(status_code=204)


@router.get("/me", response_model=AuthOut)
async def me(auth: AppAuthContext = Depends(require_app_user)) -> AuthOut:
    return AuthOut(
        token="",
        expires_at=auth.session.expires_at,
        user=auth.user,
        mqtt=auth_service.mqtt_credentials(auth.settings, auth.user),
    )


@router.patch("/me", response_model=AuthOut)
async def update_me(
    payload: ProfileUpdateIn,
    auth: AppAuthContext = Depends(require_app_user),
    session: AsyncSession = Depends(get_session),
) -> AuthOut:
    auth.user.display_name = payload.display_name.strip()
    auth.user.updated_at = utcnow()
    await session.commit()
    return AuthOut(
        token="",
        expires_at=auth.session.expires_at,
        user=auth.user,
        mqtt=auth_service.mqtt_credentials(auth.settings, auth.user),
    )


@router.post("/password", response_model=MqttCredentialsOutWrap)
async def change_password(
    payload: PasswordChangeIn,
    auth: AppAuthContext = Depends(require_app_user),
    session: AsyncSession = Depends(get_session),
) -> MqttCredentialsOutWrap:
    if not await asyncio.to_thread(
        verify_password, payload.old_password, auth.user.password_hash
    ):
        raise HTTPException(status_code=422, detail="原密码不正确")
    await auth_service.set_password(session, auth.user, payload.new_password)
    auth.user.mqtt_epoch += 1
    await auth_service.revoke_other_sessions(session, auth.user.id, auth.session.id)
    await session.commit()
    await auth_service.sync_mqtt_user(auth.settings, auth.user)
    return MqttCredentialsOutWrap(
        mqtt=auth_service.mqtt_credentials(auth.settings, auth.user)
    )


@router.post("/password/reset", response_model=MqttCredentialsOutWrap)
async def reset_password(
    payload: PasswordResetIn,
    request: Request,
    session: AsyncSession = Depends(get_session),
    settings: Settings = Depends(get_settings_dep),
) -> MqttCredentialsOutWrap:
    email = auth_service.normalize_email(payload.email)
    ok = await auth_service.verify_email_code(
        session, settings, email, "reset", payload.code
    )
    user = await auth_service.find_user_by_email(session, email)
    if not ok or user is None:
        await session.commit()
        raise HTTPException(status_code=422, detail="验证码无效或已过期")
    await auth_service.set_password(session, user, payload.new_password)
    user.mqtt_epoch += 1
    await auth_service.revoke_all_sessions(session, user.id)
    await session.commit()
    await auth_service.sync_mqtt_user(settings, user)
    return MqttCredentialsOutWrap(mqtt=auth_service.mqtt_credentials(settings, user))
