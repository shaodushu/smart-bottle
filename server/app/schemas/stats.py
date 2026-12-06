from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel

from app.schemas.event import EventOut


class StatsOut(BaseModel):
    generated_at: datetime
    system: dict
    devices: dict
    firmwares: dict
    deployments: dict
    tasks: dict
    recent_events: list[EventOut]
