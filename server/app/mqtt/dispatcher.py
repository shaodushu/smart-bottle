from __future__ import annotations

import asyncio
import logging
from datetime import timedelta

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.constants import DeviceEventType, TaskStatus
from app.core.time import utcnow
from app.db.models import Deployment, Device, FirmwareRelease, UpgradeTask
from app.mqtt.client import MqttService, MqttUnavailable
from app.mqtt.topics import topic_for
from app.services.deployment_service import active_tasks_for_devices, refresh_deployment
from app.services.event_service import add_device_event
from app.services.firmware_service import build_download_url

logger = logging.getLogger(__name__)


class OtaDispatcher:
    def __init__(
        self,
        settings: Settings,
        session_factory: async_sessionmaker[AsyncSession],
        mqtt: MqttService | None = None,
    ) -> None:
        self.settings = settings
        self.session_factory = session_factory
        self.mqtt = mqtt
        self.wake_event = asyncio.Event()
        self._stopping = asyncio.Event()

    def attach(self, mqtt: MqttService) -> None:
        self.mqtt = mqtt

    def wake(self) -> None:
        self.wake_event.set()

    async def stop(self) -> None:
        self._stopping.set()
        self.wake_event.set()

    async def run(self) -> None:
        while not self._stopping.is_set():
            try:
                await asyncio.wait_for(self.wake_event.wait(), timeout=2.0)
            except TimeoutError:
                pass
            self.wake_event.clear()
            if self._stopping.is_set():
                break
            try:
                await self.dispatch_once()
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001
                logger.exception("OTA dispatcher failed")

    async def dispatch_once(self) -> None:
        if self.mqtt is None or not self.mqtt.is_connected:
            return

        now = utcnow()
        pending_items: list[tuple[str, int, str, dict]] = []
        stale_items: list[tuple[str, int, str, dict]] = []

        async with self.session_factory() as session:
            result = await session.execute(
                select(UpgradeTask, Device)
                .join(Device, UpgradeTask.device_id == Device.id)
                .where(
                    UpgradeTask.status == TaskStatus.PENDING.value,
                    Device.online.is_(True),
                )
                .order_by(UpgradeTask.created_at.asc())
                .limit(50)
            )
            rows = list(result.all())
            active = await active_tasks_for_devices(session, [device.id for _, device in rows])
            seen_devices: set[str] = set()

            for task, device in rows:
                if device.id in active or device.id in seen_devices:
                    continue
                item = await self._build_item(session, task, device)
                if item is not None:
                    pending_items.append(item)
                    seen_devices.add(device.id)

            stale_before = now - timedelta(seconds=self.settings.command_republish_seconds)
            stale_result = await session.execute(
                select(UpgradeTask, Device)
                .join(Device, UpgradeTask.device_id == Device.id)
                .where(
                    UpgradeTask.status == TaskStatus.SENT.value,
                    Device.online.is_(True),
                    UpgradeTask.sent_at.is_not(None),
                    UpgradeTask.sent_at < stale_before,
                )
                .order_by(UpgradeTask.sent_at.asc())
                .limit(20)
            )
            sending_devices = {device_id for _, _, device_id, _ in pending_items}
            for task, device in list(stale_result.all()):
                if device.id in sending_devices:
                    continue
                item = await self._build_item(session, task, device)
                if item is not None:
                    stale_items.append(item)

        for task_id, attempt, device_id, payload in pending_items:
            try:
                await self.mqtt.publish(topic_for(self.settings, device_id, "ota/command"), payload)
            except MqttUnavailable:
                return
            except Exception:  # noqa: BLE001
                logger.exception("Failed to publish OTA command to %s", device_id)
                continue
            async with self.session_factory() as session:
                task = await session.get(UpgradeTask, task_id)
                if (
                    task is None
                    or task.attempt != attempt
                    or task.status != TaskStatus.PENDING.value
                ):
                    continue
                task.status = TaskStatus.SENT.value
                task.sent_at = now
                task.started_at = task.started_at or now
                task.updated_at = now
                deployment = await session.get(Deployment, task.deployment_id)
                if deployment is not None:
                    if deployment.started_at is None:
                        deployment.started_at = now
                    await refresh_deployment(session, deployment)
                await add_device_event(
                    session,
                    device_id,
                    DeviceEventType.OTA_COMMAND_SENT.value,
                    f"已下发 v{task.to_version} 升级指令",
                    {"task_id": task.id, "attempt": task.attempt},
                )
                await session.commit()

        for task_id, attempt, device_id, payload in stale_items:
            try:
                await self.mqtt.publish(topic_for(self.settings, device_id, "ota/command"), payload)
            except MqttUnavailable:
                return
            except Exception:  # noqa: BLE001
                logger.exception("Failed to republish OTA command to %s", device_id)
                continue
            async with self.session_factory() as session:
                task = await session.get(UpgradeTask, task_id)
                if (
                    task is not None
                    and task.attempt == attempt
                    and task.status == TaskStatus.SENT.value
                ):
                    task.sent_at = now
                    task.updated_at = now
                    await session.commit()

    async def _build_item(
        self,
        session: AsyncSession,
        task: UpgradeTask,
        device: Device,
    ) -> tuple[str, int, str, dict] | None:
        deployment = await session.get(Deployment, task.deployment_id)
        release = await session.get(FirmwareRelease, task.firmware_id)
        if deployment is None or release is None or release.deleted_at is not None:
            return None
        if deployment.cancel_requested_at is not None:
            return None
        url, expires_at = build_download_url(self.settings, release, task, device.id)
        now = utcnow()
        payload = {
            "v": 1,
            "type": "ota",
            "task_id": task.id,
            "attempt": task.attempt,
            "deployment_id": deployment.id,
            "firmware": {
                "id": release.id,
                "model": release.model,
                "version": release.version,
                "size_bytes": release.size_bytes,
                "sha256": release.sha256,
                "url": url,
                "url_expires_at": expires_at,
            },
            "issued_at": now.isoformat(),
        }
        return task.id, task.attempt, device.id, payload
