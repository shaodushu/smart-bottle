from __future__ import annotations

import re

from app.core.config import Settings

DEVICE_TOPIC_RE = re.compile(
    r"^(?P<device>[a-z0-9][a-z0-9_-]{2,63})/"
    r"(?P<suffix>status|heartbeat|hello|ota/check|ota/progress|ota/result|"
    r"drink|posture|water|reminder|command/result)$"
)
SUFFIXES = (
    "status",
    "heartbeat",
    "hello",
    "ota/check",
    "ota/progress",
    "ota/result",
    "drink",
    "posture",
    "water",
    "reminder",
    "command/result",
)
APP_TOPIC_ROOT = "smartbottle/v1/app"


def device_prefix(settings: Settings, device_id: str) -> str:
    return f"{settings.mqtt_topic_prefix}/{device_id}"


def topic_for(settings: Settings, device_id: str, suffix: str) -> str:
    return f"{device_prefix(settings, device_id)}/{suffix}"


def app_state_topic(settings: Settings, device_id: str) -> str:
    """Legacy shared topic; kept only so startup can clear retained copies."""
    return f"{APP_TOPIC_ROOT}/{device_id}/state"


def app_user_topic_prefix(settings: Settings, user_id: str) -> str:
    return f"{APP_TOPIC_ROOT}/u/{user_id}"


def app_user_state_topic(settings: Settings, user_id: str, device_id: str) -> str:
    return f"{app_user_topic_prefix(settings, user_id)}/{device_id}/state"


def subscription_topics(settings: Settings) -> list[str]:
    return [f"{settings.mqtt_topic_prefix}/+/{suffix}" for suffix in SUFFIXES]


def parse_topic(settings: Settings, topic: str) -> tuple[str, str] | None:
    prefix = settings.mqtt_topic_prefix.rstrip("/") + "/"
    if not topic.startswith(prefix):
        return None
    match = DEVICE_TOPIC_RE.fullmatch(topic[len(prefix) :])
    if not match:
        return None
    return match.group("device").lower(), match.group("suffix")
