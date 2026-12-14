from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, Field


class EmailCodeIn(BaseModel):
    email: str = Field(min_length=3, max_length=254)


class EmailCodeOut(BaseModel):
    expires_in_seconds: int


class LoginIn(BaseModel):
    """验证码登录；邮箱未注册时后端自动创建账号。"""

    email: str = Field(min_length=3, max_length=254)
    code: str = Field(min_length=4, max_length=12)


class MqttCredentialsOut(BaseModel):
    url: str
    username: str
    password: str
    topic_prefix: str


class AppUserOut(BaseModel):
    id: str
    email: str
    display_name: str
    avatar: str = ""
    created_at: datetime

    model_config = {"from_attributes": True}


class AuthOut(BaseModel):
    token: str
    expires_at: datetime
    user: AppUserOut
    mqtt: MqttCredentialsOut | None = None
    is_new_user: bool = False


class BindDeviceIn(BaseModel):
    device_id: str = Field(min_length=3, max_length=64)
    bind_code: str = Field(min_length=4, max_length=64)
