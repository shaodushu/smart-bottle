"""Local opt-in integration check. Frames never leave memory."""
import asyncio
from fastapi import HTTPException
from app.core.config import Settings
from app.services.camera_source import live_frame


async def check():
    settings = Settings()
    device = settings.debug_camera_device_id
    prod = settings.model_copy(update={"app_env": "production"})
    try:
        await live_frame(device, "", prod, True)
    except HTTPException as error:
        assert error.detail == "device_unreachable"
    else:
        raise AssertionError("Production opened the computer camera")
    frame = await live_frame(device, "", settings, True)
    assert frame.headers["x-camera-source"] == "computer"
    print("Production fallback blocked. Debug JPEG bytes:", len(frame.body))


if __name__ == "__main__":
    asyncio.run(check())
