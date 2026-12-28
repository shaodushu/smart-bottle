"""At-rest encryption for user Wi-Fi credentials.

The database stores only an authenticated ciphertext (AES-256-GCM). The key is
derived from the deployment's ``credential_secret``; changing that secret
invalidates previously stored Wi-Fi passwords (rotate deliberately).
"""

from __future__ import annotations

import base64
import hashlib
import os

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

_PREFIX = "v1:"
_AAD = b"smart-bottle:user-wifi:v1"


def _key(secret: str) -> bytes:
    return hashlib.sha256(f"smart-bottle:user-wifi:{secret}".encode("utf-8")).digest()


def encrypt_wifi_password(password: str, secret: str) -> str:
    nonce = os.urandom(12)
    ciphertext = AESGCM(_key(secret)).encrypt(
        nonce,
        str(password or "").encode("utf-8"),
        _AAD,
    )
    token = base64.urlsafe_b64encode(nonce + ciphertext).decode("ascii")
    return _PREFIX + token


def decrypt_wifi_password(token: str, secret: str) -> str:
    if not token:
        return ""
    if not token.startswith(_PREFIX):
        raise ValueError("unsupported Wi-Fi ciphertext version")
    raw = base64.urlsafe_b64decode(token[len(_PREFIX) :].encode("ascii"))
    if len(raw) < 12 + 16:
        raise ValueError("invalid Wi-Fi ciphertext")
    plaintext = AESGCM(_key(secret)).decrypt(raw[:12], raw[12:], _AAD)
    return plaintext.decode("utf-8")
