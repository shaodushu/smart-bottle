from __future__ import annotations

import sys
import time
from collections.abc import Iterator
from pathlib import Path


def read_lines(
    source: str,
    *,
    baud: int = 115200,
    follow: bool = False,
    replay_delay_ms: int = 0,
    idle_timeout: float = 0,
) -> Iterator[str]:
    """Yield text lines from stdin, a file, or a serial port.

    Source syntax:
      stdin
      file:/path/to/serial.log
      serial:/dev/cu.usbmodem1101
      serial:rfc2217://localhost:4000  (Wokwi for VS Code)
    """

    if source == "stdin":
        yield from sys.stdin
        return

    if source.startswith("file:"):
        path = Path(source[len("file:") :]).expanduser()
        if not path.exists():
            raise SystemExit(f"串口日志不存在: {path}")
        with path.open("r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                yield line
                if replay_delay_ms:
                    time.sleep(replay_delay_ms / 1000.0)
            if follow:
                while True:
                    line = handle.readline()
                    if line:
                        yield line
                    else:
                        time.sleep(0.2)
        return

    if source.startswith("serial:"):
        port = source[len("serial:") :]
        try:
            import serial  # type: ignore[import-not-found]
        except ImportError as exc:  # pragma: no cover - depends on local install
            raise SystemExit(
                "串口模式需要 pyserial，请先在 tools/device_sim 执行 `uv sync`"
            ) from exc

        last_activity = time.monotonic()

        def check_idle() -> None:
            if idle_timeout <= 0:
                return
            if time.monotonic() - last_activity >= idle_timeout:
                raise SystemExit(
                    f"[bridge] 串口 {port} 静默 {idle_timeout:g}s，主动下线"
                )

        while True:
            try:
                with serial.serial_for_url(port, baudrate=baud, timeout=1) as handle:
                    while True:
                        raw = handle.readline()
                        if raw:
                            last_activity = time.monotonic()
                            yield raw.decode("utf-8", errors="replace")
                        else:
                            check_idle()
            except KeyboardInterrupt:
                raise
            except Exception as exc:  # noqa: BLE001 - serial can fail in many ways
                print(f"[bridge] 串口 {port} 断开/打开失败: {exc}；2s 后重试", flush=True)
                check_idle()
                time.sleep(2)

    raise SystemExit(f"不支持的 --source: {source}")
