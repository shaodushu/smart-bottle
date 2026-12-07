#!/usr/bin/env bash
# Build the Wokwi VS Code/CLI firmware with PlatformIO.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$DIR/../../.." && pwd)"
PIO_BIN="${PIO_BIN:-$DIR/.venv/bin/pio}"
if [[ ! -x "$PIO_BIN" ]]; then
  if command -v pio >/dev/null 2>&1; then PIO_BIN="$(command -v pio)"; else
    echo "PlatformIO not found; set PIO_BIN or run old wokwi setup" >&2; exit 1
  fi
fi
mkdir -p "$DIR/src"
cp "$ROOT/tools/hardware_lab/firmware/desk-dock-s3/sketch.ino" "$DIR/src/main.cpp"
(cd "$DIR" && "$PIO_BIN" run -e desk-dock-s3)
echo "[wokwi-vscode] firmware: $DIR/.pio/build/desk-dock-s3/firmware.bin"
