from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field


class ActiveTaskOut(BaseModel):
    id: str
    deployment_id: str
    deployment_name: str
    status: str
    progress: int
    attempt: int
    to_version: str


class DeviceOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    name: str
    model: str
    hardware_model: str | None
    camera_device_id: str | None = None
    # 仅摄像头设备：当前占用它的主设备 ID（只读，由服务端按主设备 camera_device_id 计算）。
    linked_main_device_id: str | None = None
    fw_version: str | None
    online: bool
    offline_reason: str | None
    last_seen_at: datetime | None
    last_heartbeat_at: datetime | None
    last_online_at: datetime | None
    rssi_dbm: int | None
    uptime_s: int | None
    free_heap_bytes: int | None
    ip_address: str | None
    ssid: str | None
    weight_g: int | None
    calibration_error_g: float | None
    water_temp_c: float | None
    tds_ppm: int | None
    turbidity_ntu: float | None
    battery_pct: int | None
    distance_cm: float | None
    chip: str | None
    mac: str | None
    notes: str | None
    status: str
    provisioned_at: datetime | None
    activated_at: datetime | None
    claim_required: bool
    first_seen_at: datetime
    created_at: datetime
    updated_at: datetime
    last_seen_seconds_ago: int | None = None
    active_task: ActiveTaskOut | None = None


class HeartbeatOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    received_at: datetime
    device_ts: str | None
    fw_version: str | None
    model: str | None
    rssi_dbm: int | None
    uptime_s: int | None
    free_heap_bytes: int | None
    ip_address: str | None
    ssid: str | None
    weight_g: int | None
    calibration_error_g: float | None
    water_temp_c: float | None
    tds_ppm: int | None
    turbidity_ntu: float | None
    battery_pct: int | None
    distance_cm: float | None


class TaskBriefOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    deployment_id: str
    status: str
    progress: int
    attempt: int
    from_version: str | None
    to_version: str
    error_code: str | None
    error_message: str | None
    created_at: datetime
    sent_at: datetime | None
    completed_at: datetime | None


class DeviceBusinessOut(BaseModel):
    drink_count_today: int = 0
    drink_ml_today: int = 0
    posture_checks_today: int = 0
    posture_upright_today: int = 0
    posture_avg_score_today: int = 0
    reminder_count_today: int = 0
    last_reminder_at: datetime | None = None
    last_reminder_scene: str | None = None
    last_water_ppm: int | None = None
    last_water_at: datetime | None = None
    last_drink_at: datetime | None = None
    last_posture_at: datetime | None = None


class ActivityItemOut(BaseModel):
    kind: str
    at: datetime
    title: str
    detail: str | None = None


class DeviceOwnerOut(BaseModel):
    id: str
    email: str
    display_name: str
    bound_at: datetime


class BindCodeOut(BaseModel):
    bind_code: str
    created_at: datetime | None = None


class DeviceDetailOut(DeviceOut):
    # 已关联的摄像头完整信息；未关联为 null。
    camera: DeviceOut | None = None
    heartbeats: list[HeartbeatOut] = Field(default_factory=list)
    recent_tasks: list[TaskBriefOut] = Field(default_factory=list)
    recent_events: list[dict] = Field(default_factory=list)
    business: DeviceBusinessOut = Field(default_factory=DeviceBusinessOut)
    recent_activity: list[ActivityItemOut] = Field(default_factory=list)
    owner: DeviceOwnerOut | None = None
    bind_code: str | None = None
    bind_code_set_at: datetime | None = None


class DevicePatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=128)
    notes: str | None = Field(default=None, max_length=2000)
    camera_device_id: str | None = Field(default=None, max_length=64)
