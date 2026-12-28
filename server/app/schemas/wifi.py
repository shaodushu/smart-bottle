from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, Field


class WifiConfigIn(BaseModel):
    ssid: str = Field(min_length=1, max_length=64)
    password: str = Field(default="", max_length=64)


class WifiConfigOut(BaseModel):
    ssid: str
    password: str
    updated_at: datetime
