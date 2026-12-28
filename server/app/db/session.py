from __future__ import annotations

from pathlib import Path

from sqlalchemy import event, inspect, text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)

from app.core.config import Settings
from app.db.base import Base


def _prepare_sqlite_path(settings: Settings) -> None:
    url = make_url(settings.database_url)
    database = url.database
    if database and database != ":memory:":
        Path(database).expanduser().resolve().parent.mkdir(parents=True, exist_ok=True)
    settings.firmware_dir.mkdir(parents=True, exist_ok=True)


def create_engine(settings: Settings) -> AsyncEngine:
    _prepare_sqlite_path(settings)
    engine = create_async_engine(settings.database_url, future=True)

    @event.listens_for(engine.sync_engine, "connect")
    def _set_sqlite_pragmas(dbapi_connection, _connection_record):  # noqa: ANN001
        cursor = dbapi_connection.cursor()
        cursor.execute("PRAGMA journal_mode=WAL")
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.execute("PRAGMA busy_timeout=5000")
        cursor.execute("PRAGMA synchronous=NORMAL")
        cursor.close()

    return engine


def create_session_factory(engine: AsyncEngine) -> async_sessionmaker[AsyncSession]:
    return async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)


async def init_db(engine: AsyncEngine) -> None:
    # Import models so they are registered on Base.metadata.
    from app.db import models  # noqa: F401

    async with engine.begin() as connection:
        await connection.run_sync(Base.metadata.create_all)
        await connection.run_sync(_ensure_sqlite_columns)


def _ensure_sqlite_columns(sync_connection) -> None:  # noqa: ANN001
    """Add newly introduced optional columns to an existing SQLite DB.

    This project has no Alembic. `create_all` only creates missing tables, so a
    deployed volume from an earlier version needs explicit ALTER TABLE calls.
    Fresh databases already have the columns and this function is a no-op.
    """

    if sync_connection.dialect.name != "sqlite":
        return
    additions: dict[str, dict[str, str]] = {
        "admin_users": {
            "email": "VARCHAR(254) NOT NULL DEFAULT ''",
        },
        "app_users": {
            "avatar": "VARCHAR(16) NOT NULL DEFAULT ''",
        },
        "email_codes": {
            "code_plain": "VARCHAR(8)",
        },
        "voice_clips": {
            "audio_path": "VARCHAR(256)",
            "audio_sha256": "VARCHAR(64)",
            "audio_bytes": "INTEGER",
        },
        "posture_records": {
            "image_path": "VARCHAR(256)",
        },
        "devices": {
            "water_temp_c": "FLOAT",
            "tds_ppm": "INTEGER",
            "turbidity_ntu": "FLOAT",
            "battery_pct": "INTEGER",
            "distance_cm": "FLOAT",
            "bind_code": "VARCHAR(32)",
            "bind_code_set_at": "DATETIME",
            "status": "VARCHAR(16) NOT NULL DEFAULT 'active'",
            "hardware_model": "VARCHAR(32)",
            "camera_device_id": "VARCHAR(64)",
            "provisioned_at": "DATETIME",
            "activated_at": "DATETIME",
            "activation_token_hash": "VARCHAR(64)",
            "claim_code_hash": "VARCHAR(64)",
            "claim_code_expires_at": "DATETIME",
            "claim_code_sent_at": "DATETIME",
            "claim_code_attempts": "INTEGER NOT NULL DEFAULT 0",
            "claim_required": "BOOLEAN NOT NULL DEFAULT 0",
            "tds_active": "BOOLEAN NOT NULL DEFAULT 1",
            "tds_last_ppm": "INTEGER",
            "tds_last_at": "DATETIME",
        },
        "device_heartbeats": {
            "calibration_error_g": "FLOAT",
            "water_temp_c": "FLOAT",
            "tds_ppm": "INTEGER",
            "turbidity_ntu": "FLOAT",
            "battery_pct": "INTEGER",
            "distance_cm": "FLOAT",
        },
    }
    inspector = inspect(sync_connection)
    for table, columns in additions.items():
        existing = {column["name"] for column in inspector.get_columns(table)}
        for name, ddl in columns.items():
            if name not in existing:
                sync_connection.execute(
                    text(f'ALTER TABLE "{table}" ADD COLUMN "{name}" {ddl}')
                )
