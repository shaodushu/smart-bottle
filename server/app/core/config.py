from __future__ import annotations

from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """All runtime configuration comes from environment variables / .env."""

    app_name: str = "Smart Bottle Device API"
    app_version: str = "0.3.0"
    app_env: str = "production"
    debug_camera_device_id: str = ""
    enable_docs: bool = True
    log_level: str = "INFO"

    # Admin auth（邮箱验证码登录；admin_username 仅作审计/记录名）
    secret_key: str = "change-me-in-env"
    admin_username: str = "admin"
    admin_email: str = ""
    # 额外管理员登录邮箱（逗号分隔），启动时幂等创建/启用对应管理员行。
    admin_emails: str = ""
    admin_display_name: str = "管理员"
    admin_origins: str = "http://localhost:3000,http://127.0.0.1:3000"
    cookie_name: str = "sb_admin_session"
    cookie_secure: bool = False
    session_ttl_hours: int = 12
    login_max_failures: int = 5
    login_lock_minutes: int = 15

    # App-facing accounts / business data
    app_session_ttl_days: int = 30
    email_code_ttl_seconds: int = 600
    email_code_cooldown_seconds: int = 60
    email_code_hourly_limit: int = 5
    email_code_max_attempts: int = 5
    app_timezone_offset_minutes: int = 480
    app_data_retention_days: int = 30
    app_command_timeout_seconds: float = 12.0
    water_heartbeat_sample_seconds: int = 300
    water_heartbeat_delta_ppm: int = 10

    # Reminder scheduling
    reminder_tick_seconds: int = 30
    drink_daily_cap: int = 8
    posture_daily_cap: int = 10
    reminder_cooldown_minutes: int = 30
    posture_interval_minutes: int = 30

    # Storage
    database_url: str = "sqlite+aiosqlite:///./data/app.db"
    firmware_dir: Path = Path("./data/firmware")
    voice_audio_dir: Path = Path("./data/voices")
    posture_frame_dir: Path = Path("./data/posture_frames")
    max_firmware_bytes: int = 16 * 1024 * 1024
    require_esp_magic: bool = True
    public_base_url: str = "http://127.0.0.1:8080"
    download_token_ttl_seconds: int = 1800

    # MQTT
    mqtt_enabled: bool = True
    mqtt_host: str = "127.0.0.1"
    mqtt_port: int = 1883
    mqtt_username: str = "backend"
    mqtt_password: str = ""
    mqtt_device_username: str = "device"
    mqtt_device_password: str = ""
    mqtt_public_host: str = "127.0.0.1"
    mqtt_public_port: int = 1883
    mqtt_ws_public_url: str = "ws://127.0.0.1:8080/mqtt"
    mqtt_topic_prefix: str = "smartbottle/v1/devices"
    mqtt_client_id: str = "smartbottle-backend"
    # Per-user app credentials (Mosquitto dynamic security).
    mqtt_credential_secret: str = ""
    mqtt_dynsec_admin_username: str = "admin"
    mqtt_dynsec_admin_password: str = ""

    # Outgoing email (verification codes). Empty host = log the code instead.
    smtp_host: str = ""
    smtp_port: int = 465
    smtp_username: str = ""
    smtp_password: str = ""
    smtp_from: str = ""
    smtp_starttls: bool = False
    smtp_use_ssl: bool = True

    # Device provisioning / production line
    device_auto_register: bool = False
    station_api_keys: str = ""
    claim_code_ttl_seconds: int = 600
    claim_code_cooldown_seconds: int = 60
    claim_code_hourly_limit: int = 5
    claim_code_max_attempts: int = 5
    # 本地/演示可选：配网成功后设备联网激活即自动绑定到当前账号（免认领码）。
    # 默认关闭，保持标准接入流程的邮件认领码归属校验；演示环境可显式设 true。
    app_auto_bind_after_provision: bool = False

    # Device / OTA behavior
    device_offline_after_seconds: int = 90
    command_republish_seconds: int = 120
    task_total_timeout_seconds: int = 1800
    heartbeat_retention_days: int = 7
    max_deployment_targets: int = 500

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
    )

    @property
    def admin_origin_list(self) -> list[str]:
        return [item.strip() for item in self.admin_origins.split(",") if item.strip()]

    @property
    def sync_database_url(self) -> str:
        return self.database_url.replace("+aiosqlite", "")

    @property
    def station_api_key_list(self) -> list[str]:
        return [item.strip() for item in self.station_api_keys.split(",") if item.strip()]

    @property
    def credential_secret(self) -> str:
        return self.mqtt_credential_secret or self.secret_key


@lru_cache
def get_settings() -> Settings:
    return Settings()
