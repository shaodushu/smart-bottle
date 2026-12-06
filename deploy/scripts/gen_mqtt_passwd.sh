#!/usr/bin/env bash
set -euo pipefail

# Generate deploy/mosquitto/passwd from deploy/.env (or a path passed as $1).
# Usage: ./deploy/scripts/gen_mqtt_passwd.sh [env-file]

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"
ENV_FILE="${1:-deploy/.env}"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "env file not found: $ENV_FILE" >&2
  echo "cp deploy/.env.example deploy/.env and fill in the passwords first." >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

: "${MQTT_PASSWORD:?MQTT_PASSWORD is required}"
: "${MQTT_DEVICE_PASSWORD:?MQTT_DEVICE_PASSWORD is required}"
if [[ "$MQTT_PASSWORD" == CHANGE_ME* || "$MQTT_DEVICE_PASSWORD" == CHANGE_ME* ]]; then
  echo "refusing placeholder MQTT passwords; edit $ENV_FILE first" >&2
  exit 1
fi

mkdir -p deploy/mosquitto
docker run --rm \
  -e BACKEND_PASS="$MQTT_PASSWORD" \
  -e DEVICE_PASS="$MQTT_DEVICE_PASSWORD" \
  -v "$ROOT_DIR/deploy/mosquitto:/work" \
  "${MOSQUITTO_IMAGE:-eclipse-mosquitto:2}" \
  sh -c 'mosquitto_passwd -b -c /work/passwd backend "$BACKEND_PASS" && mosquitto_passwd -b /work/passwd device "$DEVICE_PASS"'

# The broker container must be able to read the file; it contains hashes only.
chmod 644 deploy/mosquitto/passwd
echo "wrote deploy/mosquitto/passwd (backend + device users)"
