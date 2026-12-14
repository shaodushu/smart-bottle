from __future__ import annotations

import asyncio
import json
import logging
from typing import Any

import aiomqtt

from app.core.config import Settings

logger = logging.getLogger(__name__)

CONTROL_TOPIC = "$CONTROL/dynamic-security/v1"
RESPONSE_TOPIC = "$CONTROL/dynamic-security/v1/response"
# Responses are broadcast to every admin connection and correlationData is not
# echoed, so exactly one control connection may be open at a time.
_CONTROL_LOCK = asyncio.Lock()

# Mosquitto reports these instead of failing when applying an idempotent change.
IGNORABLE_ERRORS = (
    "Role already exists",
    "ACL with this topic already exists",
    "Client already exists",
    "Internal error",
    "Client not found",
    "Role not found",
)

APP_USER_ROLE = "app-user"
DEVICE_ROLE = "device"
BACKEND_ROLE = "backend"


class DynsecUnavailable(RuntimeError):
    pass


class DynsecAdmin:
    """Tiny client for the Mosquitto dynamic-security control topic."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    @property
    def enabled(self) -> bool:
        return bool(
            self.settings.mqtt_enabled
            and self.settings.mqtt_dynsec_admin_password
            and self.settings.mqtt_host
        )

    async def _execute(self, commands: list[dict[str, Any]]) -> list[dict[str, Any]]:
        if not self.enabled:
            raise DynsecUnavailable("dynsec 未配置")
        async with _CONTROL_LOCK:
            try:
                async with asyncio.timeout(5):
                    async with aiomqtt.Client(
                        hostname=self.settings.mqtt_host,
                        port=self.settings.mqtt_port,
                        username=self.settings.mqtt_dynsec_admin_username,
                        password=self.settings.mqtt_dynsec_admin_password,
                        identifier=f"smartbottle-dynsec-{id(commands)}",
                        protocol=aiomqtt.ProtocolVersion.V311,
                    ) as client:
                        await client.subscribe(RESPONSE_TOPIC, qos=1)
                        await client.publish(
                            CONTROL_TOPIC,
                            json.dumps({"commands": commands}),
                            qos=1,
                        )
                        async for message in client.messages:
                            if str(message.topic) != RESPONSE_TOPIC:
                                continue
                            payload = json.loads(message.payload or b"{}")
                            responses = payload.get("responses")
                            if isinstance(responses, list):
                                return responses
            except TimeoutError as exc:
                raise DynsecUnavailable("dynsec 响应超时") from exc
            except Exception as exc:  # noqa: BLE001
                raise DynsecUnavailable(str(exc)) from exc
        raise DynsecUnavailable("dynsec 无响应")

    async def run(self, commands: list[dict[str, Any]], *, strict: bool = False) -> None:
        responses = await self._execute(commands)
        if strict and len(responses) != len(commands):
            raise DynsecUnavailable("dynsec 响应数量不匹配")
        for response in responses:
            error = response.get("error")
            if not error:
                continue
            if any(text in error for text in IGNORABLE_ERRORS):
                logger.debug("dynsec 幂等提示: %s", error)
                continue
            raise DynsecUnavailable(error)

    # -- high level helpers -------------------------------------------------

    async def ensure_user(self, user_id: str, password: str) -> None:
        await self.run(
            [
                {
                    "command": "createClient",
                    "username": user_id,
                    "password": password,
                    "clientid": "",
                    "textname": "",
                    "textdescription": "",
                    "groups": [],
                    "roles": [{"rolename": APP_USER_ROLE}],
                }
            ]
        )
        await self.set_password(user_id, password)
        # A disabled client keeps refusing the (new) password, so re-enabling is
        # part of "this account is usable again" (admin enable, login).
        await self.enable(user_id)

    async def set_password(self, user_id: str, password: str) -> None:
        await self.run(
            [{"command": "setClientPassword", "username": user_id, "password": password}]
        )

    async def ensure_device(self, device_id: str, password: str) -> None:
        """Create/refresh a per-device dynsec client (idempotent)."""
        await self.run(
            [
                {
                    "command": "createClient",
                    "username": device_id,
                    "password": password,
                    "clientid": "",
                    "textname": "",
                    "textdescription": "provisioned device",
                    "groups": [],
                    "roles": [{"rolename": DEVICE_ROLE}],
                }
            ]
        )
        await self.set_password(device_id, password)
        await self.enable(device_id)

    async def disable(self, user_id: str) -> None:
        await self.run([{"command": "disableClient", "username": user_id}])

    async def enable(self, user_id: str) -> None:
        await self.run([{"command": "enableClient", "username": user_id}])

    async def delete_user(self, user_id: str) -> None:
        await self.run([{"command": "deleteClient", "username": user_id}])


def _role(name: str) -> dict[str, Any]:
    return {
        "command": "createRole",
        "rolename": name,
        "textname": "",
        "textdescription": "",
    }


def _acl(role: str, acltype: str, topic: str) -> dict[str, Any]:
    return {
        "command": "addRoleACL",
        "rolename": role,
        "acltype": acltype,
        "topic": topic,
        "allow": True,
    }


def broker_setup_commands(settings: Settings) -> list[dict[str, Any]]:
    device_topic = f"{settings.mqtt_topic_prefix}/#"
    device_scoped = f"{settings.mqtt_topic_prefix}/%c/#"
    root = settings.mqtt_topic_prefix.rsplit("/", 1)[0]
    legacy_app_topic = f"{root}/app/#"
    user_topic = f"{root}/app/u/%u/#"

    commands: list[dict[str, Any]] = [
        _role(BACKEND_ROLE),
        _acl(BACKEND_ROLE, "publishClientSend", device_topic),
        _acl(BACKEND_ROLE, "publishClientReceive", device_topic),
        _acl(BACKEND_ROLE, "subscribePattern", device_topic),
        _acl(BACKEND_ROLE, "publishClientSend", legacy_app_topic),
        _acl(BACKEND_ROLE, "subscribePattern", "$SYS/broker/version"),
        _role(DEVICE_ROLE),
        _acl(DEVICE_ROLE, "publishClientSend", device_scoped),
        _acl(DEVICE_ROLE, "publishClientReceive", device_scoped),
        _acl(DEVICE_ROLE, "subscribePattern", device_scoped),
        _role(APP_USER_ROLE),
        _acl(APP_USER_ROLE, "subscribePattern", user_topic),
        _acl(APP_USER_ROLE, "publishClientReceive", user_topic),
        {
            "command": "createClient",
            "username": settings.mqtt_username or "backend",
            "password": settings.mqtt_password,
            "clientid": "",
            "textname": "",
            "textdescription": "",
            "groups": [],
            "roles": [{"rolename": BACKEND_ROLE}],
        },
        {
            "command": "deleteClient",
            "username": "app",
        },
    ]
    if settings.mqtt_device_password:
        commands.append(
            {
                "command": "createClient",
                "username": settings.mqtt_device_username or "device",
                "password": settings.mqtt_device_password,
                "clientid": "",
                "textname": "",
                "textdescription": "",
                "groups": [],
                "roles": [{"rolename": DEVICE_ROLE}],
            }
        )
    else:
        # Production uses one dynsec client per provisioned device. Keep the
        # legacy shared client only in labs that explicitly set a password.
        commands.append(
            {
                "command": "deleteClient",
                "username": settings.mqtt_device_username or "device",
            }
        )
    return commands


async def ensure_broker_setup(settings: Settings) -> bool:
    """Create the dynsec roles/clients the platform needs (idempotent).

    Returns False when dynsec is not configured or the broker did not apply the
    setup, so callers can retry while the broker is still booting.
    """
    admin = DynsecAdmin(settings)
    if not admin.enabled:
        logger.info("未配置 dynsec 管理密码，跳过 broker 角色初始化")
        return False
    try:
        await admin.run(broker_setup_commands(settings))
    except DynsecUnavailable as exc:
        logger.warning("dynsec 角色初始化失败: %s", exc)
        return False
    logger.info("dynsec 角色/客户端已就绪")
    return True

