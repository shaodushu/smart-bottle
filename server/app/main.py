from __future__ import annotations

import asyncio
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.api.admin.auth import router as auth_router
from app.api.admin.deployments import router as deployments_router
from app.api.admin.devices import router as devices_router
from app.api.admin.events import router as events_router
from app.api.admin.firmwares import router as firmwares_router
from app.api.admin.stats import router as stats_router
from app.api.app.router import router as app_router
from app.api.device.download import router as device_download_router
from app.core.config import Settings, get_settings
from app.core.logging import configure_logging
from app.core.time import utcnow
from app.db.seed import seed_admin
from app.db.session import create_engine, create_session_factory, init_db
from app.mqtt.client import MqttService
from app.mqtt.dispatcher import OtaDispatcher
from app.mqtt.handlers import MessageHandler
from app.services.app_state_service import AppStatePublisher
from app.services.command_service import CommandBroker
from app.services.device_service import mark_all_offline_on_startup
from app.workers.online_sweeper import OnlineSweeper
from app.workers.reminder_scheduler import ReminderScheduler
from app.workers.retention import RetentionWorker
from app.workers.task_sweeper import TaskSweeper

logger = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings: Settings = app.state.settings
    configure_logging(settings.log_level)
    if settings.secret_key == "change-me-in-env":
        logger.warning("SECRET_KEY 仍是默认值，Demo 环境也请设置随机密钥")

    engine = create_engine(settings)
    session_factory = create_session_factory(engine)
    app.state.engine = engine
    app.state.session_factory = session_factory
    app.state.started_at = utcnow()

    await init_db(engine)
    async with session_factory() as session:
        await seed_admin(session, settings)
        changed = await mark_all_offline_on_startup(session)
        if changed:
            await session.commit()

    tasks: list[asyncio.Task] = []
    if settings.mqtt_enabled:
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
    app.include_router(events_router)
    app.include_router(device_download_router)
    app.include_router(app_router)

    @app.get("/healthz")
    async def healthz() -> dict:
        return {"status": "ok", "version": settings.app_version}

    @app.get("/readyz")
    async def readyz() -> dict:
        return {"status": "ready"}

    return app


app = create_app()
