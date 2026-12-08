from __future__ import annotations

import pytest

from app.services.mqtt_admin import DynsecAdmin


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
