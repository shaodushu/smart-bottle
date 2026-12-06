from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, ConfigDict


class FirmwareOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    model: str
    version: str
    original_filename: str
    size_bytes: int
    sha256: str
    notes: str | None
    uploaded_by: str | None = None
    created_at: datetime
    deleted_at: datetime | None
    deployment_count: int = 0
