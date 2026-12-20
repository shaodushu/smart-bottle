from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, Field


class AdminEmailCodeIn(BaseModel):
    email: str = Field(min_length=3, max_length=254)


class AdminEmailCodeOut(BaseModel):
    expires_in_seconds: int


class LoginRequest(BaseModel):
    """管理员邮箱验证码登录。"""

    email: str = Field(min_length=3, max_length=254)
    code: str = Field(min_length=4, max_length=12)


class UserOut(BaseModel):
    id: int
    username: str
    email: str = ""
    display_name: str


class AuthOut(BaseModel):
    user: UserOut
    csrf_token: str
    expires_at: datetime
