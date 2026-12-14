from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field


class ProvisioningTaskCreate(BaseModel):
    device_id: str = Field(min_length=3, max_length=64)
    model: str = Field(default="smart-bottle-s3", max_length=32)
    name: str | None = Field(default=None, max_length=128)
    wifi_ssid: str | None = Field(default=None, max_length=64)
    wifi_pass: str | None = Field(default=None, max_length=64)
    firmware_version: str | None = Field(default=None, max_length=32)
    rework: bool = False


class ProvisioningTaskCreated(BaseModel):
    task_id: str
    device_id: str
    model: str
    status: str
    rework: bool


class ProvisioningTaskOut(BaseModel):
    task_id: str
    device_id: str
    device_name: str | None
    device_status: str | None
    model: str
    status: str
    result: str | None
    fw_version: str | None
    firmware_sha256: str | None
    station_id: str | None
    error: str | None
    created_by: str | None
    created_at: datetime
    fetched_at: datetime | None
    flashed_at: datetime | None


class StationIdentity(BaseModel):
    device_id: str
    model: str
    mqtt_username: str
    mqtt_password: str
    mqtt_uri: str
    api_base: str
    activation_token: str
    wifi_ssid: str | None = None
    wifi_pass: str | None = None
    firmware_version: str | None = None


class StationTaskOut(BaseModel):
    task_id: str
    status: str
    identity: StationIdentity


class StationResultIn(BaseModel):
    result: Literal["success", "failed"]
    station_id: str | None = Field(default=None, max_length=64)
    fw_version: str | None = Field(default=None, max_length=32)
    firmware_sha256: str | None = Field(default=None, max_length=64)
    error: str | None = Field(default=None, max_length=512)


class StationResultOut(BaseModel):
    task_id: str
    status: str
    device_id: str


class StationPairStartIn(BaseModel):
    station_name: str = Field(min_length=1, max_length=128)
    token_hash: str = Field(pattern=r"^[0-9a-f]{64}$")


class StationPairStartOut(BaseModel):
    pairing_id: str
    user_code: str
    device_code: str
    expires_at: datetime
    poll_interval_seconds: int = 2


class StationPairPollIn(BaseModel):
    device_code: str = Field(min_length=16, max_length=128)


class StationPairPollOut(BaseModel):
    status: str
    station_id: str | None = None


class StationOut(BaseModel):
    station_id: str
    name: str
    status: str
    user_code: str | None
    created_at: datetime
    expires_at: datetime | None
    approved_at: datetime | None
    last_used_at: datetime | None
    revoked_at: datetime | None


class ActivationIn(BaseModel):
    device_id: str = Field(min_length=3, max_length=64)
    activation_token: str = Field(min_length=8, max_length=128)
    fw_version: str | None = Field(default=None, max_length=32)
    model: str | None = Field(default=None, max_length=32)


class ActivationOut(BaseModel):
    device_id: str
    status: str


class ClaimCodeOut(BaseModel):
    message: str


class ClaimCodeResendIn(BaseModel):
    email: str = Field(min_length=3, max_length=254)
