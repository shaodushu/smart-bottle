from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, Field


class ProvisioningTaskCreate(BaseModel):
    device_id: str = Field(min_length=3, max_length=64)
    model: str = Field(default="camera-stream-s3", max_length=32)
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
