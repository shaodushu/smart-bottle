#!/usr/bin/env bash
# Build the camera-stream-s3 firmware with PlatformIO.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"
mkdir -p src
cp sketch.ino src/main.cpp
PIO_BIN="${PIO_BIN:-pio}"
"$PIO_BIN" run -e camera-stream-s3
