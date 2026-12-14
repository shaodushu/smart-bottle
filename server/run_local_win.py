"""Local Windows launcher for the smart-bottle backend.

Why this wrapper exists
-----------------------
On Windows two things break the stock `uvicorn` CLI/`uvicorn.run()` path:

1. aiomqtt / paho-mqtt needs the *Selector* event loop (it uses
   loop.add_reader / add_writer). uvicorn forces the Proactor loop on Windows,
   which raises `NotImplementedError` from add_reader, so the MQTT client can
   never connect.
2. The MQTT broker in the project's Compose stack is Mosquitto (Linux image).

This launcher builds a uvicorn Server and runs it on a Selector loop, which is
what the Linux Docker image does implicitly. It is a local-dev convenience only;
the supported deployment path remains `deploy/compose.yaml`.

Usage (from the `server/` directory, inside the project's venv):

    python run_local_win.py
"""
import asyncio
import os
import sys

if sys.platform == "win32":
    asyncio.set_event_loop_policy(asyncio.WindowsSelectorEventLoopPolicy())

import uvicorn  # noqa: E402  (import after the policy is set)


def main() -> None:
    # Bind all interfaces by default so the ESP32 on the LAN can reach the
    # activation endpoint (http://<pc-ip>:8080/api/v1/device/activate).
    host = os.environ.get("SB_HOST", "0.0.0.0")
    port = int(os.environ.get("SB_PORT", "8080"))
    config = uvicorn.Config("app.main:app", host=host, port=port, log_level="info")
    server = uvicorn.Server(config)
    # asyncio.run() creates the loop from the current policy -> Selector on Windows.
    asyncio.run(server.serve())


if __name__ == "__main__":
    main()
