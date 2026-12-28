#!/usr/bin/env bash
# Build the smart-bottle-s3 firmware with PlatformIO.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"
mkdir -p src
cp sketch.ino src/main.cpp
# 可选环境名：默认 smart-bottle-s3；bottle-v2 manifest 传入 bottle-v2。
ENV_NAME="${1:-smart-bottle-s3}"
# 本机默认没有 pio；有 uv 时用 uvx 跑同一版本，避免另装一套 PlatformIO。
if [[ -n "${PIO_BIN:-}" ]]; then
  PIO=("$PIO_BIN")
elif command -v pio >/dev/null 2>&1; then
  PIO=(pio)
elif command -v uvx >/dev/null 2>&1; then
  # Prefer the cached package: lab/production networks are often offline.
  if uvx --offline --from platformio pio --version >/dev/null 2>&1; then
    PIO=(uvx --offline --from platformio pio)
  else
    PIO=(uvx --from platformio pio)
  fi
else
  echo "需要 pio 或 uvx（brew install platformio / brew install uv）" >&2
  exit 1
fi

"${PIO[@]}" run -e "$ENV_NAME"
