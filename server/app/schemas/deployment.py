from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class DeploymentCreate(BaseModel):
    name: str | None = Field(default=None, max_length=128)
    firmware_id: str
    target_type: Literal["all", "devices"] = "all"
    device_ids: list[str] | None = None
    online_only: bool = False
    exclude_current_version: bool = True


class FirmwareBrief(BaseModel):
    id: str
    version: str
    model: str


class TargetBrief(BaseModel):
    type: str
    device_ids: list[str] | None
    online_only: bool
    exclude_current_version: bool


class DeploymentOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    name: str
    status: str
    firmware: FirmwareBrief
    target: TargetBrief
    total_count: int
    pending_count: int
    in_progress_count: int
    success_count: int
    failed_count: int
    cancelled_count: int
    progress_percent: int
    cancel_requested_at: datetime | None
    created_at: datetime
    started_at: datetime | None
    completed_at: datetime | None
    updated_at: datetime


class DeploymentCreateResult(BaseModel):
    deployment: DeploymentOut
    skipped: list[str] = Field(default_factory=list)


class TaskDevice(BaseModel):
    id: str
    name: str
    model: str
    online: bool


class TaskOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    deployment_id: str
    attempt: int
    status: str
    progress: int
    from_version: str | None
    to_version: str
    sent_at: datetime | None
    started_at: datetime | None
    last_report_at: datetime | None
    completed_at: datetime | None
    error_code: str | None
    error_message: str | None
    cancel_requested_at: datetime | None
    created_at: datetime
    device: TaskDevice | None = None


class DeploymentDetailOut(DeploymentOut):
    tasks: list[TaskOut] = Field(default_factory=list)


class RetryRequest(BaseModel):
    device_ids: list[str] | None = None


class RetryResult(BaseModel):
    retried: int
    skipped: int


class CancelResult(BaseModel):
    cancelled: int
    applying: int
    status: str
