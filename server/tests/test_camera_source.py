import pytest
from fastapi import HTTPException
from app.core.config import Settings
from app.services import camera_source as cam
from app.services.storage import safe_resolve


@pytest.mark.parametrize("env,debug,target,allowed", [
    ("production", True, "a", False),
    ("development", False, "a", False),
    ("development", True, "b", False),
    ("development", True, "a", True),
])
async def test_switch_and_recover(env, debug, target, allowed, monkeypatch):
    settings = Settings(app_env=env, debug_camera_device_id=target)
    frames = iter([(b"esp", ""), (None, "camera_unavailable"),
                   (None, "frame_failed"), (b"esp", "")])
    monkeypatch.setattr(cam, "board_frame", lambda _: next(frames))
    calls = []
    monkeypatch.setattr(cam, "computer_frame", lambda: calls.append(1) or b"pc")
    for source in ("board", "computer", "computer", "board"):
        if source == "computer" and not allowed:
            with pytest.raises(HTTPException) as error:
                await cam.live_frame("a", "", settings, debug)
            assert error.value.status_code == 503
        else:
            result = await cam.live_frame("a", "", settings, debug)
            assert result.headers["x-camera-source"] == source
    assert len(calls) == (2 if allowed else 0)


async def test_both_failed(monkeypatch):
    settings = Settings(app_env="development", debug_camera_device_id="a")
    monkeypatch.setattr(cam, "computer_frame", lambda: None)
    with pytest.raises(HTTPException) as error:
        await cam.live_frame("a", "", settings, True)
    assert error.value.detail == "computer_failed"


def test_storage_boundary(tmp_path):
    assert safe_resolve(tmp_path, "a.bin") == tmp_path / "a.bin"
    with pytest.raises(HTTPException):
        safe_resolve(tmp_path, "../outside.bin")
