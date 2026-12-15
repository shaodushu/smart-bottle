from __future__ import annotations

import os
import re
import uuid
from datetime import timedelta
from pathlib import Path
from urllib.parse import urlencode

from fastapi import HTTPException, UploadFile
from sqlalchemy import func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.constants import DeviceModel
from app.core.time import utcnow
from app.db.models import Deployment, FirmwareRelease, UpgradeTask
from app.services.signing import sign_download_token, verify_download_token
from app.services.storage import safe_resolve, stream_upload_to_file

VERSION_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
ALLOWED_MODELS = {
    DeviceModel.DESK_DOCK.value,
    DeviceModel.BOTTLE_BASE.value,
    DeviceModel.SMART_BOTTLE.value,
}


def normalize_version(raw: str) -> str:
    value = str(raw or "").strip().lower()
    if value.startswith("v"):
        value = value[1:]
    match = VERSION_RE.fullmatch(value)
    if not match:
        raise HTTPException(
            status_code=422,
            detail="固件版本需为 X.Y.Z 格式",
        )
    return f"{int(match.group(1))}.{int(match.group(2))}.{int(match.group(3))}"


def normalize_firmware_model(raw: str) -> str:
    value = str(raw or "").strip().lower()
    if value not in ALLOWED_MODELS:
        raise HTTPException(
            status_code=422,
            detail="不支持的设备型号",
        )
    return value


async def save_firmware(
    session: AsyncSession,
    *,
    upload: UploadFile,
    model: str,
    version: str,
    notes: str | None,
    uploaded_by_id: int | None,
    settings: Settings,
) -> FirmwareRelease:
    model = normalize_firmware_model(model)
    version = normalize_version(version)
    filename = Path(upload.filename or "").name
    if not filename.lower().endswith(".bin"):
        raise HTTPException(
            status_code=422,
            detail="只接受 .bin 固件文件",
        )

    firmware_id = str(uuid.uuid4())
    temp_dir = settings.firmware_dir / ".tmp"
    temp_path = temp_dir / f"{firmware_id}.part"
    size, sha256 = await stream_upload_to_file(upload, temp_path, settings)
    if size == 0:
        temp_path.unlink(missing_ok=True)
        raise HTTPException(status_code=422, detail="固件文件为空")

    if settings.require_esp_magic:
        with temp_path.open("rb") as handle:
            magic = handle.read(1)
        if magic != b"\xe9":
            temp_path.unlink(missing_ok=True)
            raise HTTPException(
                status_code=422,
                detail="不是有效的 ESP32 应用镜像（magic 0xE9 校验失败）",
            )

    existing = await session.scalar(
        select(FirmwareRelease).where(
            FirmwareRelease.model == model,
            or_(
                FirmwareRelease.version == version,
                FirmwareRelease.sha256 == sha256,
            ),
        )
    )
    if existing is not None:
        temp_path.unlink(missing_ok=True)
        reason = "版本已存在" if existing.version == version else "相同内容的固件已存在"
        raise HTTPException(status_code=409, detail=reason)

    relative_path = f"{model}/{firmware_id}.bin"
    final_path = settings.firmware_dir / relative_path
    final_path.parent.mkdir(parents=True, exist_ok=True)
    os.replace(temp_path, final_path)

    release = FirmwareRelease(
        id=firmware_id,
        model=model,
        version=version,
        original_filename=filename[:255],
        stored_path=relative_path,
        size_bytes=size,
        sha256=sha256,
        notes=notes,
        uploaded_by_id=uploaded_by_id,
    )
    session.add(release)
    try:
        await session.commit()
    except IntegrityError as exc:
        await session.rollback()
        final_path.unlink(missing_ok=True)
        raise HTTPException(status_code=409, detail="固件版本或内容重复") from exc
    await session.refresh(release)
    return release


def file_for_release(settings: Settings, release: FirmwareRelease) -> Path:
    return safe_resolve(settings.firmware_dir, release.stored_path)


def build_download_url(
    settings: Settings,
    release: FirmwareRelease,
    task: UpgradeTask,
    device_id: str,
) -> tuple[str, str]:
    expires_at = utcnow() + timedelta(seconds=settings.download_token_ttl_seconds)
    claims = {
        "firmware_id": release.id,
        "model": release.model,
        "version": release.version,
        "sha256": release.sha256,
        "task_id": task.id,
        "device_id": device_id,
    }
    token = sign_download_token(settings, claims)
    query = urlencode({"token": token})
    url = (
        f"{settings.public_base_url.rstrip('/')}/api/v1/device/firmware/"
        f"{release.id}/download?{query}"
    )
    return url, expires_at.isoformat()


async def resolve_signed_download(
    session: AsyncSession,
    *,
    release_id: str,
    token: str,
    settings: Settings,
) -> tuple[FirmwareRelease, Path]:
    claims = verify_download_token(settings, token)
    if claims is None:
        raise HTTPException(status_code=403, detail="下载链接无效或已过期")

    if claims.get("firmware_id") != release_id:
        raise HTTPException(status_code=403, detail="下载链接与固件不匹配")

    release = await session.get(FirmwareRelease, release_id)
    if release is None or release.deleted_at is not None:
        raise HTTPException(status_code=404, detail="固件不存在")
    if (
        claims.get("model") != release.model
        or claims.get("version") != release.version
        or claims.get("sha256") != release.sha256
    ):
        raise HTTPException(status_code=403, detail="下载链接与固件不匹配")

    task_id = claims.get("task_id")
    device_id = claims.get("device_id")
    if not task_id or not device_id:
        raise HTTPException(status_code=403, detail="下载链接缺少任务信息")

    task = await session.get(UpgradeTask, task_id)
    if task is None or task.device_id != device_id or task.firmware_id != release.id:
        raise HTTPException(status_code=403, detail="下载链接与升级任务不匹配")
    if task.status == "cancelled":
        raise HTTPException(status_code=403, detail="升级任务已取消")

    deployment = await session.get(Deployment, task.deployment_id)
    if deployment is not None and deployment.cancel_requested_at is not None:
        raise HTTPException(status_code=403, detail="升级任务已取消")

    path = file_for_release(settings, release)
    if not path.is_file():
        raise HTTPException(status_code=404, detail="固件文件缺失")
    return release, path


async def delete_firmware(session: AsyncSession, release: FirmwareRelease) -> None:
    deployment_count = await session.scalar(
        select(func.count(Deployment.id)).where(Deployment.firmware_id == release.id)
    )
    if deployment_count:
        raise HTTPException(status_code=409, detail="该固件已被升级任务使用，不能删除")
    release.deleted_at = utcnow()
    await session.commit()
