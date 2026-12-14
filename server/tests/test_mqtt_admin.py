from __future__ import annotations

import pytest

from app.core.config import Settings
from app.services.mqtt_admin import DynsecAdmin, broker_setup_commands


class RecordingAdmin(DynsecAdmin):
    """DynsecAdmin with the broker replaced by a command recorder."""

    def __init__(self) -> None:
        self.commands: list[list[dict]] = []

    async def run(self, commands: list[dict], *, strict: bool = False) -> None:  # noqa: ARG002
        self.commands.append(commands)


def _names(commands: list[list[dict]]) -> list[str]:
    return [cmd[0]["command"] for cmd in commands]


@pytest.mark.asyncio
async def test_ensure_user_re_enables_client() -> None:
    """A disabled dynsec client must be enabled after a password change.

    Regression: disable -> enable used to leave the broker client disabled, so
    login handed out credentials the broker refused.
    """
    admin = RecordingAdmin()
    await admin.ensure_user("user-1", "pw")
    assert _names(admin.commands) == ["createClient", "setClientPassword", "enableClient"]
    assert admin.commands[-1][0]["username"] == "user-1"


def test_broker_setup_removes_legacy_shared_device_client() -> None:
    settings = Settings(
        admin_password="test-password",
        secret_key="test-secret",
        mqtt_device_password="",
    )
    commands = broker_setup_commands(settings)
    assert {"command": "deleteClient", "username": "device"} in commands
    assert not any(
        command["command"] == "createClient" and command["username"] == "device"
        for command in commands
    )


def test_broker_setup_keeps_shared_device_client_in_lab() -> None:
    settings = Settings(
        admin_password="test-password",
        secret_key="test-secret",
        mqtt_device_password="lab-password",
    )
    commands = broker_setup_commands(settings)
    assert any(
        command["command"] == "createClient" and command["username"] == "device"
        for command in commands
    )
