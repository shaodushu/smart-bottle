from __future__ import annotations

import asyncio
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.api.admin.auth import router as auth_router
from app.api.admin.deployments import router as deployments_router
from app.api.admin.devices import router as devices_router
from app.api.admin.email_codes import router as admin_email_codes_router
from app.api.admin.events import router as events_router
from app.api.admin.firmwares import router as firmwares_router
from app.api.admin.provisioning import router as admin_provisioning_router
from app.api.admin.stats import router as stats_router
from app.api.admin.users import router as users_router
from app.api.app.auth import router as app_auth_router
from app.api.app.router import router as app_router
from app.api.device.activate import router as device_activate_router
from app.api.device.download import router as device_download_router
from app.api.station import router as station_router
from app.core.config import Settings, get_settings
from app.core.logging import configure_logging
from app.core.time import utcnow
from app.db.seed import seed_admins
from app.db.session import create_engine, create_session_factory, init_db
from app.mqtt.client import MqttService
from app.mqtt.dispatcher import OtaDispatcher
from app.mqtt.handlers import MessageHandler
from app.mqtt.topics import app_state_topic
from app.services import auth_service
from app.services.app_state_service import AppStatePublisher
from app.services.binding_service import all_device_ids, ensure_device_bind_codes
from app.services.command_service import CommandBroker
from app.services.device_service import mark_all_offline_on_startup
from app.services.mqtt_admin import ensure_broker_setup
from app.workers.online_sweeper import OnlineSweeper
from app.workers.reminder_scheduler import ReminderScheduler
from app.workers.retention import RetentionWorker
from app.workers.task_sweeper import TaskSweeper

logger = logging.getLogger(__name__)


async def _ensure_dynsec(settings: Settings) -> None:
    """Create dynsec roles/clients before the backend MQTT client connects.

    The broker starts with only the dynsec `admin` account, so the `backend`
    client cannot log in until it exists — this must not wait on MQTT.
    """
    for attempt in range(1, 6):
        try:
            await ensure_broker_setup(settings)
            return
        except Exception as exc:  # noqa: BLE001 - broker may still be booting
            logger.warning("dynsec 初始化第 %s 次失败: %s", attempt, exc)
            await asyncio.sleep(min(2 * attempt, 10))
    logger.warning("dynsec 初始化多次失败，MQTT 可能无法连接")


async def _purge_legacy_retained(
    settings: Settings,
    mqtt: MqttService,
    session_factory,
) -> None:
    """After the backend client connects, drop retained app state from the old
    shared topic (it used to be readable by anyone holding the `app` password).
    """
    try:
        await asyncio.wait_for(mqtt.connected.wait(), timeout=60)
    except TimeoutError:
        logger.warning("MQTT 未在 60s 内连接，跳过旧 retained 清理")
        return
    async with session_factory() as session:
        device_ids = await all_device_ids(session)
    for device_id in device_ids:
        try:
            await mqtt.clear_retained(app_state_topic(settings, device_id))
        except Exception:  # noqa: BLE001
            logger.debug("清理旧 app state topic 失败: %s", device_id)


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings: Settings = app.state.settings
    configure_logging(settings.log_level)
    if settings.secret_key == "change-me-in-env":
        logger.warning("SECRET_KEY 仍是默认值，生产环境也请设置随机密钥")

    engine = create_engine(settings)
    session_factory = create_session_factory(engine)
    app.state.engine = engine
    app.state.session_factory = session_factory
    app.state.started_at = utcnow()

    await init_db(engine)
    async with session_factory() as session:
        await seed_admins(session, settings)
        changed = await mark_all_offline_on_startup(session)
        if changed:
            await session.commit()
        filled = await auth_service.backfill_profiles(session)
        if filled:
            logger.info("已为 %s 个历史 App 账号补齐随机昵称/头像", filled)
    await ensure_device_bind_codes(session_factory)

    tasks: list[asyncio.Task] = []
    if settings.mqtt_enabled:
        # The broker only knows the dynsec admin account on first start, so the
        # backend/device clients must exist before MqttService connects.
        await _ensure_dynsec(settings)
        dispatcher = OtaDispatcher(settings, session_factory)
        publisher = AppStatePublisher(settings, session_factory)
        broker = CommandBroker(settings)
        handler = MessageHandler(
            settings,
            session_factory,
            dispatcher,
            publisher=publisher,
            commands=broker,
        )
        mqtt = MqttService(settings, handler)
        dispatcher.attach(mqtt)
        publisher.attach(mqtt)
        broker.attach(mqtt)
        scheduler = ReminderScheduler(settings, session_factory, publisher)
        scheduler.attach(mqtt)
        app.state.dispatcher = dispatcher
        app.state.mqtt = mqtt
        app.state.command_broker = broker
        app.state.app_state_publisher = publisher
        tasks.extend(
            [
                asyncio.create_task(mqtt.run(), name="mqtt-client"),
                asyncio.create_task(
                    _purge_legacy_retained(settings, mqtt, session_factory),
                    name="legacy-retained-cleanup",
                ),
                asyncio.create_task(dispatcher.run(), name="ota-dispatcher"),
                asyncio.create_task(
                    OnlineSweeper(settings, session_factory, publisher).run(),
                    name="online-sweeper",
                ),
                asyncio.create_task(
                    TaskSweeper(settings, session_factory).run(), name="task-sweeper"
                ),
                asyncio.create_task(
                    RetentionWorker(settings, session_factory).run(), name="retention"
                ),
                asyncio.create_task(scheduler.run(), name="reminder-scheduler"),
            ]
        )
        logger.info("MQTT/OTA/app background workers started")
    else:
        app.state.dispatcher = None
        app.state.mqtt = None
        app.state.command_broker = None
        app.state.app_state_publisher = None

    try:
        yield
    finally:
        for task in tasks:
            task.cancel()
        if tasks:
            await asyncio.gather(*tasks, return_exceptions=True)
        await engine.dispose()


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    app = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        lifespan=lifespan,
        docs_url="/docs" if settings.enable_docs else None,
        redoc_url=None,
        openapi_url="/openapi.json" if settings.enable_docs else None,
    )
    app.state.settings = settings

    app.include_router(auth_router)
    app.include_router(devices_router)
    app.include_router(firmwares_router)
    app.include_router(deployments_router)
    app.include_router(stats_router)
    app.include_router(users_router)
    app.include_router(events_router)
    app.include_router(admin_email_codes_router)
    app.include_router(device_download_router)
    app.include_router(device_activate_router)
    app.include_router(admin_provisioning_router)
    app.include_router(station_router)
    app.include_router(app_auth_router)
    app.include_router(app_router)

    @app.get("/healthz")
    async def healthz() -> dict:
        return {"status": "ok", "version": settings.app_version}

    @app.get("/readyz")
    async def readyz() -> dict:
        return {"status": "ready"}

    return app


app = create_app()
