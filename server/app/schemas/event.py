from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, ConfigDict


class EventOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    device_id: str
    type: str
    message: str | None
    meta: dict | None
    created_at: datetime
    device_name: str | None = None


class AuditOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    actor_username: str | None
    action: str
    target_type: str | None
    target_id: str | None
    detail: dict | None
    ip_address: str | None
    user_agent: str | None
    created_at: datetime
