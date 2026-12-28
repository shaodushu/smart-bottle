from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator


class AppTimeRange(BaseModel):
    start: int = Field(ge=0, le=1439)
    end: int = Field(ge=1, le=1440)

    @model_validator(mode="after")
    def _check(self) -> AppTimeRange:
        if self.start >= self.end:
            raise ValueError("时段开始时间必须早于结束时间")
        return self


class AppSettingsIn(BaseModel):
    model_config = ConfigDict(extra="ignore")

    design_mode: str = "vibe"
    drink_goal: int = Field(default=8, ge=1, le=24)
    drink_reminder_minutes: int = Field(default=60, ge=1, le=1440)
    posture_reminder_rounds: int = Field(default=2, ge=1, le=10)
    # 每日提醒上限：现场测试可从 App 直接改（1–50 次）。
    drink_daily_cap: int = Field(default=8, ge=1, le=50)
    posture_daily_cap: int = Field(default=10, ge=1, le=50)
    drink_reminder_enabled: bool = True
    posture_reminder_enabled: bool = True
    drink_windows: list[AppTimeRange] = Field(
        default_factory=lambda: [AppTimeRange(start=9 * 60, end=21 * 60)]
    )
    posture_windows: list[AppTimeRange] = Field(
        default_factory=lambda: [AppTimeRange(start=9 * 60, end=21 * 60)]
    )
    dnd_range: AppTimeRange | None = None
    water_low: int = Field(default=300, ge=0, le=2000)
    water_high: int = Field(default=500, ge=0, le=2000)
    muted: bool = False
    volume: int = Field(default=60, ge=0, le=100)

    @model_validator(mode="after")
    def _check(self) -> AppSettingsIn:
        if self.water_low >= self.water_high:
            raise ValueError("水质上限必须大于下限")
        if len(self.drink_windows) > 5 or len(self.posture_windows) > 5:
            raise ValueError("生效时段最多 5 段")
        return self


class AppCameraOut(BaseModel):
    """主设备关联的独立摄像头（camera-v1）；旧一体板该字段为 null。"""

    id: str
    name: str
    model: str
    online: bool
    fw_version: str | None = None
    ip_address: str | None = None
    last_seen_at: datetime | None = None


class AppDeviceOut(BaseModel):
    id: str
    name: str
    model: str
    online: bool
    weight_g: int = 0
    calibration_error_g: float | None = None
    signal: str = "弱"
    last_heartbeat_label: str = "还没心跳"
    ssid: str = ""
    water_temp_c: float | None = None
    tds_ppm: int | None = None
    # TDS 探头状态：False = 没在水中（暂未开启检测）；tds_last_* = 最近一次有效读数。
    tds_active: bool = True
    tds_last_ppm: int | None = None
    tds_last_at: datetime | None = None
    turbidity_ntu: float | None = None
    battery_pct: int | None = None
    distance_cm: float | None = None
    fw_version: str | None = None
    last_seen_at: datetime | None = None
    paired: bool = True
    camera: AppCameraOut | None = None


class DeviceOptionOut(BaseModel):
    id: str
    name: str
    model: str
    online: bool
    last_seen_at: datetime | None
    last_seen_label: str = ""
    weight_g: int | None = None
    tds_ppm: int | None = None
    battery_pct: int | None = None


class WaterReadingOut(BaseModel):
    time: datetime
    ppm: int
    grade: Literal["good", "medium", "bad"]


class DrinkEventOut(BaseModel):
    time: datetime
    type: Literal["drank", "missed", "refill", "away"]
    amount_ml: int = 0
    away_minutes: int = 0


class DrinkDayOut(BaseModel):
    date: str
    goal_at_day: int
    events: list[DrinkEventOut]


class PostureRecordOut(BaseModel):
    time: datetime
    result: Literal["upright", "slouch"]
    score: int
    confidence: float
    # 该条记录对应的抓拍画面（PostureRecord 主键）；没有截图时为 null。
    frame_id: int | None = None


class PostureFrameOut(BaseModel):
    id: int
    time: datetime
    result: Literal["upright", "slouch"]
    score: int
    confidence: float


class PostureDayOut(BaseModel):
    date: str
    records: list[PostureRecordOut]


class ReminderSummaryOut(BaseModel):
    today_count: int
    last_at_label: str
    last_scene_label: str
    next_at_label: str


class VoiceClipOut(BaseModel):
    id: str
    name: str
    source: str
    duration_seconds: float
    subtitle: str | None = None
    created_at: datetime | None = None
    has_audio: bool = False


class VoiceRenameIn(BaseModel):
    device_id: str = Field(min_length=3, max_length=64)
    name: str = Field(min_length=1, max_length=20)


class VoiceLibraryOut(BaseModel):
    clips: dict[str, list[VoiceClipOut]]
    current_ids: dict[str, str]


class UserOut(BaseModel):
    name: str


class BootstrapOut(BaseModel):
    server_time: datetime
    user: UserOut
    device: AppDeviceOut
    settings: AppSettingsIn
    drink_days: list[DrinkDayOut]
    posture_today: PostureDayOut
    water_readings: list[WaterReadingOut]
    voices: VoiceLibraryOut
    reminder: ReminderSummaryOut


class AppStateOut(BaseModel):
    v: int = 1
    device_id: str
    ts: datetime
    today_date: str
    device: AppDeviceOut
    drink_events: list[DrinkEventOut]
    posture_records: list[PostureRecordOut]
    water_readings: list[WaterReadingOut]
    reminder: ReminderSummaryOut


class SettingsUpdateIn(BaseModel):
    device_id: str
    settings: AppSettingsIn


class WaterMeasureIn(BaseModel):
    device_id: str
    low: int = Field(default=300, ge=0, le=2000)
    high: int = Field(default=500, ge=0, le=2000)


class PostureCheckIn(BaseModel):
    device_id: str


class WeightActionIn(BaseModel):
    device_id: str


class WeightCalibrateIn(BaseModel):
    device_id: str
    known_g: float = Field(ge=10, le=5000)


class WeightCalibrationOut(BaseModel):
    ok: bool = True
    weight_g: int
    scale: float | None = None
    offset: int | None = None


class VoiceAddIn(BaseModel):
    device_id: str
    scene: Literal["drink", "posture"]
    source: Literal["builtin", "text", "recording", "upload"] = "text"
    text: str = Field(default="", max_length=60)
    clip_name: str = Field(default="", max_length=60)
    duration_seconds: float = Field(default=8.2, ge=0.1, le=120)


class VoiceSelectIn(BaseModel):
    device_id: str
    scene: Literal["drink", "posture"]
    clip_id: str


class VoiceResetIn(BaseModel):
    device_id: str
    scene: Literal["drink", "posture"]
