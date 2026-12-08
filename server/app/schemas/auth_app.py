from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field

EmailPurpose = Literal["register", "reset"]


class EmailCodeIn(BaseModel):
    email: str = Field(min_length=3, max_length=254)
    purpose: EmailPurpose = "register"


class EmailCodeOut(BaseModel):
    expires_in_seconds: int


class RegisterIn(BaseModel):
    email: str = Field(min_length=3, max_length=254)
    code: str = Field(min_length=4, max_length=12)
    password: str = Field(min_length=8, max_length=128)
    display_name: str = Field(default="", max_length=32)


class LoginIn(BaseModel):
    email: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=1, max_length=128)


class MqttCredentialsOut(BaseModel):
    url: str
    username: str
    password: str
    topic_prefix: str


class AppUserOut(BaseModel):
    id: str
    email: str
    display_name: str
    created_at: datetime

    model_config = {"from_attributes": True}


class AuthOut(BaseModel):
    token: str
    expires_at: datetime
    user: AppUserOut
    mqtt: MqttCredentialsOut | None = None


class ProfileUpdateIn(BaseModel):
    display_name: str = Field(min_length=1, max_length=32)


class PasswordChangeIn(BaseModel):
    old_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


class PasswordResetIn(BaseModel):
    email: str = Field(min_length=3, max_length=254)
    code: str = Field(min_length=4, max_length=12)
    new_password: str = Field(min_length=8, max_length=128)


class MqttCredentialsOutWrap(BaseModel):
    mqtt: MqttCredentialsOut | None = None


class BindDeviceIn(BaseModel):
    device_id: str = Field(min_length=3, max_length=64)
    bind_code: str = Field(min_length=4, max_length=64)
