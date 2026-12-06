from __future__ import annotations

import json
import re
from dataclasses import dataclass

from .profiles import DeviceProfile, iso_now

SBJSON_PREFIX = "SBJSON:"
ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")

STANDARD_TYPES = {
    "hello",
    "status",
    "heartbeat",
    "ota/check",
    "ota/progress",
    "ota/result",
}

LAB_TYPES = {
    "telemetry": "lab/telemetry",
    "sensor": "lab/telemetry",
    "posture": "lab/posture",
    "posture_event": "lab/posture",
}

TELEMETRY_KEYS = (
    "weight_g",
    "calibration_error_g",
    "water_temp_c",
    "tds_ppm",
    "turbidity_ntu",
    "battery_pct",
    "level_cm",
    "distance_cm",
)


@dataclass(frozen=True)
class NormalizedMessage:
    suffix: str
    payload: dict


def strip_ansi(line: str) -> str:
    return ANSI_RE.sub("", line)


def parse_sbjson(line: str) -> dict | None:
    """Parse one firmware line.

    Accepts `SBJSON:{...}` (preferred) and plain JSON so that a hand-copied
    serial log or a simple test fixture still works. Boot logs are ignored.
    """

    text = strip_ansi(line).strip()
    if not text:
        return None
    if text.startswith(SBJSON_PREFIX):
        text = text[len(SBJSON_PREFIX) :].strip()
    if not text.startswith("{"):
        return None
    try:
        data = json.loads(text)
    except (json.JSONDecodeError, UnicodeDecodeError):
        return None
    return data if isinstance(data, dict) else None


def normalize_message(
    data: dict,
    *,
    device_id: str,
    profile: DeviceProfile,
    default_name: str | None = None,
    ts: str | None = None,
) -> NormalizedMessage | None:
    message_type = str(data.get("type") or "").strip()
    if message_type in STANDARD_TYPES:
        suffix = message_type
    elif message_type in LAB_TYPES:
        suffix = LAB_TYPES[message_type]
    else:
        return None

    payload = {key: value for key, value in data.items() if key != "type"}
    payload["v"] = 1
    payload["device_id"] = device_id
    payload.setdefault("ts", ts or iso_now())

    if suffix in {"hello", "status", "heartbeat"}:
        payload.setdefault("model", profile.model)

    if suffix == "hello":
        payload.setdefault("chip", profile.chip)
        payload.setdefault("name", default_name or profile.default_name)

    if suffix == "status":
        payload.setdefault("online", True)

    if suffix == "lab/telemetry":
        readings = payload.get("readings")
        if not isinstance(readings, dict):
            readings = {}
            for key in TELEMETRY_KEYS:
                if key in payload:
                    readings[key] = payload.pop(key)
            payload["readings"] = readings

    return NormalizedMessage(suffix=suffix, payload=payload)


def normalize_sbjson_line(
    line: str,
    *,
    device_id: str,
    profile: DeviceProfile,
    default_name: str | None = None,
    ts: str | None = None,
) -> NormalizedMessage | None:
    data = parse_sbjson(line)
    if data is None:
        return None
    return normalize_message(
        data,
        device_id=device_id,
        profile=profile,
        default_name=default_name,
        ts=ts,
    )


def normalize_posture_event(
    line: str,
    *,
    device_id: str,
    profile: DeviceProfile,
) -> NormalizedMessage | None:
    """Map a posture_lab events/*.jsonl row to a lab-only MQTT message.

    Only round labels and alerts are forwarded; frame-level landmarks and
    images stay on disk.
    """

    text = strip_ansi(line).strip()
    if not text.startswith("{"):
        return None
    try:
        data = json.loads(text)
    except (json.JSONDecodeError, UnicodeDecodeError):
        return None
    if not isinstance(data, dict):
        return None
    event_type = str(data.get("type") or "")
    if event_type not in {"round_labeled", "alert"}:
        return None
    return NormalizedMessage(
        suffix="lab/posture",
        payload={
            "v": 1,
            "device_id": device_id,
            "model": profile.model,
            "ts": data.get("ts_iso") or iso_now(),
            "event": event_type,
            "data": data.get("data") or {},
        },
    )
