from __future__ import annotations

from itsdangerous import BadSignature, SignatureExpired, URLSafeTimedSerializer

from app.core.config import Settings

_SALT = "firmware-download-v1"


def _serializer(settings: Settings) -> URLSafeTimedSerializer:
    return URLSafeTimedSerializer(settings.secret_key, salt=_SALT)


def sign_download_token(settings: Settings, claims: dict) -> str:
    return _serializer(settings).dumps(claims)


def verify_download_token(settings: Settings, token: str) -> dict | None:
    try:
        value = _serializer(settings).loads(token, max_age=settings.download_token_ttl_seconds)
    except (BadSignature, SignatureExpired):
        return None
    return value if isinstance(value, dict) else None
