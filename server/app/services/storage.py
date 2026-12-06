from __future__ import annotations

import hashlib
from pathlib import Path

from fastapi import HTTPException, UploadFile, status

from app.core.config import Settings


async def stream_upload_to_file(
    upload: UploadFile,
    destination: Path,
    settings: Settings,
) -> tuple[int, str]:
    """Stream an upload to disk while hashing; returns (size, sha256)."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    sha = hashlib.sha256()
    size = 0
    try:
        with destination.open("wb") as handle:
            while True:
                chunk = await upload.read(1024 * 1024)
                if not chunk:
                    break
                size += len(chunk)
                if size > settings.max_firmware_bytes:
                    raise HTTPException(
                        status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                        detail=f"固件超过上限 {settings.max_firmware_bytes} 字节",
                    )
                sha.update(chunk)
                handle.write(chunk)
    except Exception:
        destination.unlink(missing_ok=True)
        raise
    return size, sha.hexdigest()


def safe_resolve(base: Path, relative: str) -> Path:
    candidate = (base / relative).resolve()
    root = base.resolve()
    if not str(candidate).startswith(str(root) + "/") and candidate != root:
        raise HTTPException(status_code=400, detail="非法固件路径")
    return candidate
