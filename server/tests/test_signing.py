from __future__ import annotations

import time

from app.services.signing import sign_download_token, verify_download_token


def test_download_token_tamper_and_expiry(app) -> None:
    settings = app.state.settings
    claims = {
        "firmware_id": "fw-1",
        "model": "desk-dock-s3",
        "version": "1.1.0",
        "sha256": "abc",
        "task_id": "task-1",
        "device_id": "sim-dock-01",
    }
    token = sign_download_token(settings, claims)
    assert verify_download_token(settings, token) == claims
    assert verify_download_token(settings, token + "tampered") is None

    settings.download_token_ttl_seconds = 0
    expired = sign_download_token(settings, claims)
    time.sleep(1.1)
    assert verify_download_token(settings, expired) is None
