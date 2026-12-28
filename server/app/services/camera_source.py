"""Board first. Only a local developer can enable the computer camera."""
import asyncio
import ipaddress
import logging
import os
from pathlib import Path
import subprocess
import urllib.error
import urllib.request

from fastapi import HTTPException, Response

from app.core.config import Settings

log = logging.getLogger(__name__)
_lock = asyncio.Lock()
_last_source = {}


def board_frame(ip: str):
    try:
        addr = ipaddress.IPv4Address(ip.strip())
    except ValueError:
        return None, "device_unreachable"
    if addr.is_loopback or addr.is_unspecified:
        return None, "device_unreachable"
    try:
        with urllib.request.urlopen(f"http://{addr}/jpg", timeout=3) as response:
            data = response.read(2 * 1024 * 1024)
            if data.startswith(b"\xff\xd8") and data.endswith(b"\xff\xd9"):
                return data, ""
            return None, "frame_failed"
    except urllib.error.HTTPError as exc:
        with exc:
            if exc.code == 503 and b"camera_unavailable" in exc.read(256):
                return None, "camera_unavailable"
        return None, "frame_failed"
    except OSError:
        return None, "device_unreachable"


def computer_frame():
    lab = Path(__file__).resolve().parents[3] / "tools" / "posture_lab"
    python = lab / ".venv" / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    try:
        command = [str(python), str(lab / "debug_frame.py")]
        if os.name == "nt" and (pipe := os.environ.get("SB_CAMERA_PIPE")):
            with open(r"\\.\pipe" + "\\" + pipe, "rb") as stream:
                size = int.from_bytes(stream.read(4), "little")
                if not 0 < size <= 2 * 1024 * 1024:
                    return None
                data = stream.read(size)
        else:
            data = subprocess.run(
                command, capture_output=True, timeout=8, check=True,
            ).stdout
        if data.startswith(b"\xff\xd8") and data.endswith(b"\xff\xd9"):
            return data
    except (OSError, subprocess.SubprocessError):
        log.exception("Computer camera capture failed")
    return None


async def live_frame(
    device_id: str, ip: str, settings: Settings, debug: bool, *, source: str = "board"
):
    data, failure = await asyncio.to_thread(board_frame, ip)
    source_state = source
    if (not data and debug and settings.app_env == "development"
            and device_id and device_id == settings.debug_camera_device_id):
        async with _lock:
            data = await asyncio.to_thread(computer_frame)
        source_state = "computer" if data else "computer_failed"
    if not data and source_state == source:
        source_state = "unavailable"
    state = (source_state, failure)
    if _last_source.get(device_id) != state:
        log.warning(
            "Camera device=%s source=%s board_error=%s", device_id, source_state, failure
        )
        _last_source[device_id] = state
    if not data:
        reason = "computer_failed" if source_state == "computer_failed" else failure
        raise HTTPException(status_code=503, detail=reason)
    return Response(content=data, media_type="image/jpeg", headers={
        "Cache-Control": "no-store", "X-Camera-Source": source_state,
        "X-Board-Error": failure,
    })
