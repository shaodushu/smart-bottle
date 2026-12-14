from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import string

from pwdlib import PasswordHash

password_hash = PasswordHash.recommended()

BIND_CODE_ALPHABET = "abcdefghjkmnpqrstuvwxyz23456789"
EMAIL_CODE_DIGITS = 6
MQTT_PASSWORD_LENGTH = 32


def hash_password(password: str) -> str:
    return password_hash.hash(password)


def verify_password(password: str, password_digest: str) -> bool:
    try:
        return password_hash.verify(password, password_digest)
    except Exception:  # noqa: BLE001 - malformed hashes are just bad credentials
        return False


def generate_session_token() -> str:
    return secrets.token_urlsafe(32)


def hash_session_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def hash_station_token(token: str) -> str:
    """Hash a per-station bearer token (the CLI hashes locally too)."""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def generate_csrf_token() -> str:
    return secrets.token_urlsafe(32)


def constant_time_equals(left: str, right: str) -> bool:
    return secrets.compare_digest(left.encode("utf-8"), right.encode("utf-8"))


def generate_email_code() -> str:
    """Six-digit numeric code, zero padded."""
    return f"{secrets.randbelow(10**EMAIL_CODE_DIGITS):0{EMAIL_CODE_DIGITS}d}"


def hash_email_code(code: str, secret: str) -> str:
    return hmac.new(
        secret.encode("utf-8"), f"email:{code.strip()}".encode(), hashlib.sha256
    ).hexdigest()


def generate_bind_code(groups: int = 3, group_len: int = 4) -> str:
    """Human-transcribable code like `a3f9-k2mq-7bxd`."""
    parts = [
        "".join(secrets.choice(BIND_CODE_ALPHABET) for _ in range(group_len))
        for _ in range(groups)
    ]
    return "-".join(parts)


def normalize_bind_code(code: str) -> str:
    return "".join(
        ch for ch in str(code or "").strip().lower() if ch in string.ascii_lowercase + string.digits
    )


def hash_activation_token(secret: str, device_id: str, token: str) -> str:
    """Hash the per-device activation token (never store it in plaintext)."""
    return hmac.new(
        secret.encode("utf-8"),
        f"activate:{device_id}:{token.strip()}".encode(),
        hashlib.sha256,
    ).hexdigest()


def hash_claim_code(secret: str, device_id: str, code: str) -> str:
    """Hash an emailed claim code; bound to the device id."""
    normalized = "".join(str(code or "").split()).lower()
    return hmac.new(
        secret.encode("utf-8"),
        f"claim:{device_id}:{normalized}".encode(),
        hashlib.sha256,
    ).hexdigest()


def derive_mqtt_password(secret: str, user_id: str, epoch: int) -> str:
    digest = hmac.new(
        secret.encode("utf-8"), f"mqtt:{user_id}:{epoch}".encode(), hashlib.sha256
    ).digest()
    return base64.urlsafe_b64encode(digest).decode("ascii").rstrip("=")[:MQTT_PASSWORD_LENGTH]
