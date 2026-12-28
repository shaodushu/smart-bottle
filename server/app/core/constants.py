from __future__ import annotations

from enum import StrEnum


class DeviceModel(StrEnum):
    DESK_DOCK = "desk-dock-s3"
    BOTTLE_BASE = "bottle-base-c3"
    SMART_BOTTLE = "smart-bottle-s3"
    UNKNOWN = "unknown"


# 硬件型号（写入 Device.hardware_model；旧 CHECK 约束只允许 DeviceModel 的三个旧值）。
# 注意：旧款带摄像头一体板仍上报 smart-bottle-s3，不重命名，避免既有设备/OTA 断档。
BOTTLE_V2_MODEL = "bottle-v2"
CAMERA_V1_MODEL = "camera-v1"
FIRMWARE_MODELS = frozenset(
    {
        DeviceModel.DESK_DOCK.value,
        DeviceModel.BOTTLE_BASE.value,
        DeviceModel.SMART_BOTTLE.value,
        BOTTLE_V2_MODEL,
        CAMERA_V1_MODEL,
    }
)
# 允许创建烧录任务的型号：带摄像头一体板 / 不带摄像头主控 / 独立摄像头。
PROVISIONING_MODELS = frozenset(
    {
        DeviceModel.DESK_DOCK.value,
        DeviceModel.BOTTLE_BASE.value,
        DeviceModel.SMART_BOTTLE.value,
        BOTTLE_V2_MODEL,
        CAMERA_V1_MODEL,
    }
)
CAMERA_MODELS = frozenset({CAMERA_V1_MODEL})


class OfflineReason(StrEnum):
    LWT = "lwt"
    STALE = "stale"
    BACKEND_START = "backend_start"
    NEVER = "never"


class DeviceStatus(StrEnum):
    PENDING = "pending"
    ACTIVE = "active"
    BOUND = "bound"
    DISABLED = "disabled"
    RETIRED = "retired"


class ProvisioningTaskStatus(StrEnum):
    PENDING = "pending"
    FETCHED = "fetched"
    SUCCESS = "success"
    FAILED = "failed"


class StationStatus(StrEnum):
    PENDING = "pending"
    ACTIVE = "active"
    DENIED = "denied"
    REVOKED = "revoked"
    EXPIRED = "expired"


class FirmwareStatus(StrEnum):
    ACTIVE = "active"
    DELETED = "deleted"


class DeploymentStatus(StrEnum):
    PENDING = "pending"
    RUNNING = "running"
    SUCCESS = "success"
    PARTIAL = "partial"
    FAILED = "failed"
    CANCELLED = "cancelled"


class TaskStatus(StrEnum):
    PENDING = "pending"
    SENT = "sent"
    DOWNLOADING = "downloading"
    VERIFYING = "verifying"
    APPLYING = "applying"
    SUCCESS = "success"
    FAILED = "failed"
    CANCELLED = "cancelled"


ACTIVE_TASK_STATUSES = {
    TaskStatus.SENT,
    TaskStatus.DOWNLOADING,
    TaskStatus.VERIFYING,
    TaskStatus.APPLYING,
}

TERMINAL_TASK_STATUSES = {
    TaskStatus.SUCCESS,
    TaskStatus.FAILED,
    TaskStatus.CANCELLED,
}

TASK_RANK: dict[str, int] = {
    TaskStatus.PENDING: 0,
    TaskStatus.SENT: 1,
    TaskStatus.DOWNLOADING: 2,
    TaskStatus.VERIFYING: 3,
    TaskStatus.APPLYING: 4,
    TaskStatus.SUCCESS: 5,
    TaskStatus.FAILED: 5,
    TaskStatus.CANCELLED: 5,
}


class DeviceEventType(StrEnum):
    REGISTERED = "registered"
    PROVISIONED = "provisioned"
    ACTIVATED = "activated"
    REVOKED = "revoked"
    CLAIM_CODE_SENT = "claim_code_sent"
    ONLINE = "online"
    OFFLINE = "offline"
    FW_CHANGED = "fw_changed"
    BOUND = "bound"
    UNBOUND = "unbound"
    OTA_COMMAND_SENT = "ota_command_sent"
    OTA_SUCCESS = "ota_success"
    OTA_FAILED = "ota_failed"
    OTA_CANCELLED = "ota_cancelled"
    OTA_SKIPPED_CURRENT = "ota_skipped_current"
