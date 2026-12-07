#!/usr/bin/env bash
# Wokwi CLI live bridge: wokwi-cli stdout -> sb-sim bridge -> MQTT.
# Requires WOKWI_CLI_TOKEN in the environment; never write the token to disk.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$DIR/../../.." && pwd)"
FIRMWARE="$ROOT/tools/hardware_lab/firmware/desk-dock-s3"
DEVICE_SIM="$ROOT/tools/device_sim"
WOKWI_CLI="${WOKWI_CLI:-wokwi-cli}"
UV_BIN="${UV_BIN:-uv}"
DEVICE_ID="${DEVICE_ID:-wokwi-dock-01}"
MODEL="${MODEL:-desk-dock-s3}"
WOKWI_TIMEOUT_MS="${WOKWI_TIMEOUT_MS:-300000}"
MQTT_HOST="${MQTT_HOST:-127.0.0.1}"
MQTT_PORT="${MQTT_PORT:-1883}"
MQTT_TRANSPORT="${MQTT_TRANSPORT:-tcp}"
MQTT_WS_PATH="${MQTT_WS_PATH:-/mqtt}"
MQTT_DEVICE_USERNAME="${MQTT_DEVICE_USERNAME:-device}"
DEMO_POSTURE_INTERVAL="${DEMO_POSTURE_INTERVAL:-20}"

: "${WOKWI_CLI_TOKEN:?请先 export WOKWI_CLI_TOKEN=<Wokwi CI token>}"
export WOKWI_CLI_TOKEN
command -v "$WOKWI_CLI" >/dev/null 2>&1 || { echo "未找到 wokwi-cli" >&2; exit 1; }
command -v "$UV_BIN" >/dev/null 2>&1 || { echo "未找到 uv" >&2; exit 1; }
[[ -f "$DIR/.pio/build/desk-dock-s3/firmware.bin" ]] || "$DIR/build.sh"
if [[ -z "${MQTT_DEVICE_PASSWORD:-}" && -f "$ROOT/deploy/.env" ]]; then
  set -a; source "$ROOT/deploy/.env"; set +a
fi
: "${MQTT_DEVICE_PASSWORD:?缺少 MQTT_DEVICE_PASSWORD}"

echo "[wokwi-cli] device=$DEVICE_ID timeout=${WOKWI_TIMEOUT_MS}ms (free plan is 5 min/session)"
(
  cd "$DIR"
  "$WOKWI_CLI" . --quiet --timeout "$WOKWI_TIMEOUT_MS" 2>&1
) | (
  cd "$DEVICE_SIM"
  "$UV_BIN" run sb-sim bridge \
    --device-id "$DEVICE_ID" --model "$MODEL" --source stdin \
    --no-presence --demo-posture-interval "$DEMO_POSTURE_INTERVAL" \
    --heartbeat-interval 60 \
    --mqtt-host "$MQTT_HOST" --mqtt-port "$MQTT_PORT" \
    --mqtt-username "$MQTT_DEVICE_USERNAME" \
    --mqtt-password-env MQTT_DEVICE_PASSWORD \
    --mqtt-transport "$MQTT_TRANSPORT" --mqtt-ws-path "$MQTT_WS_PATH"
)
