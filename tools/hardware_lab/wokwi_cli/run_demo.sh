#!/usr/bin/env bash
# Wokwi 固件仿真 → sb-sim bridge → 后端。
#
# 设备/水质/喝水数据来自 Wokwi 固件；坐姿/提醒回执由 bridge 合成。
# 免费 Wokwi CI 计划单次仿真 5 分钟，start 会用一个守护循环自动重启。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DIR="$ROOT/tools/hardware_lab/wokwi_cli"
FIRMWARE="$ROOT/tools/hardware_lab/firmware/desk-dock-s3"
DEVICE_SIM="$ROOT/tools/device_sim"
LOG_DIR="$DIR/logs"
RUN_DIR="$DIR/.run"

DEVICE_ID="${DEVICE_ID:-wokwi-dock-01}"
MODEL="${MODEL:-desk-dock-s3}"
WOKWI_CLI="${WOKWI_CLI:-wokwi-cli}"
UV_BIN="${UV_BIN:-uv}"
WOKWI_DIAGRAM="${WOKWI_DIAGRAM:-$FIRMWARE/diagram.json}"
DEMO_POSTURE_INTERVAL="${DEMO_POSTURE_INTERVAL:-20}"
MQTT_HOST="${MQTT_HOST:-127.0.0.1}"
MQTT_PORT="${MQTT_PORT:-1883}"
MQTT_TRANSPORT="${MQTT_TRANSPORT:-tcp}"
MQTT_WS_PATH="${MQTT_WS_PATH:-/mqtt}"
MQTT_DEVICE_USERNAME="${MQTT_DEVICE_USERNAME:-device}"

usage() {
  cat <<'EOF'
用法: run_demo.sh <start|stop|status|build|setup|logs>

  start   编译（如缺固件）并启动 Wokwi CLI + bridge 守护循环
  stop    停止本脚本启动的 Wokwi CLI/bridge
  status  查看循环、CLI、bridge 状态和最近日志
  build   只编译固件（PlatformIO）
  setup   创建 .venv 并安装 PlatformIO（首次约数 GB 工具链）
  logs    跟踪 demo 日志

环境变量:
  WOKWI_CLI_TOKEN        必填；Wokwi CI token，不要写进仓库
  PIO_BIN                PlatformIO 可执行文件；默认 .venv/bin/pio 或 PATH 中的 pio
  WOKWI_CLI              wokwi-cli 路径；默认 PATH 中的 wokwi-cli
  DEVICE_ID              默认 wokwi-dock-01
  MQTT_HOST/PORT         默认 127.0.0.1:1883
  MQTT_TRANSPORT         tcp 或 websockets
  MQTT_WS_PATH           websockets 路径，默认 /mqtt
  MQTT_DEVICE_PASSWORD   设备 MQTT 密码；本机缺省时从 deploy/.env 读取
  MQTT_DEVICE_USERNAME   默认 device
  DEMO_POSTURE_INTERVAL  bridge 合成坐姿的间隔秒数，0 关闭
EOF
}

require_file() {
  [[ -f "$1" ]] || { echo "缺少文件: $1" >&2; exit 1; }
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "未找到命令: $1" >&2
    exit 1
  }
}

pio_bin() {
  if [[ -n "${PIO_BIN:-}" ]]; then
    echo "$PIO_BIN"
  elif [[ -x "$DIR/.venv/bin/pio" ]]; then
    echo "$DIR/.venv/bin/pio"
  elif command -v pio >/dev/null 2>&1; then
    command -v pio
  else
    echo "未找到 PlatformIO。先运行: $0 setup" >&2
    exit 1
  fi
}

build() {
  require_file "$FIRMWARE/sketch.ino"
  mkdir -p "$DIR/src"
  cp "$FIRMWARE/sketch.ino" "$DIR/src/main.cpp"
  local pio
  pio="$(pio_bin)"
  echo "[wokwi] building with $pio"
  (cd "$DIR" && "$pio" run)
  require_file "$DIR/.pio/build/desk-dock-s3/firmware.bin"
  echo "[wokwi] firmware: $DIR/.pio/build/desk-dock-s3/firmware.bin"
}

setup() {
  echo "[wokwi] creating $DIR/.venv and installing PlatformIO"
  python3 -m venv "$DIR/.venv"
  "$DIR/.venv/bin/pip" install -q "platformio==6.2.0"
  echo "[wokwi] PlatformIO installed; first build downloads ESP32 toolchain (several GB)"
}

is_running() {
  [[ -f "$RUN_DIR/loop.pid" ]] && kill -0 "$(cat "$RUN_DIR/loop.pid")" 2>/dev/null
}

start() {
  : "${WOKWI_CLI_TOKEN:?请先 export WOKWI_CLI_TOKEN=<Wokwi CI token>}"
  export WOKWI_CLI_TOKEN
  require_cmd "$WOKWI_CLI"
  require_cmd "$UV_BIN"
  require_file "$DIR/demo.scenario.yaml"
  require_file "$FIRMWARE/sketch.ino"

  if is_running; then
    echo "Wokwi demo 已在运行 (pid $(cat "$RUN_DIR/loop.pid"))；先 stop" >&2
    exit 1
  fi
  if pgrep -f "sb-sim bridge --device-id $DEVICE_ID" >/dev/null 2>&1; then
    echo "已有 $DEVICE_ID 的 bridge 在运行；先 stop 或换 DEVICE_ID" >&2
    exit 1
  fi

  if [[ ! -f "$DIR/.pio/build/desk-dock-s3/firmware.bin" ]]; then
    build
  fi

  if [[ -z "${MQTT_DEVICE_PASSWORD:-}" && -f "$ROOT/deploy/.env" ]]; then
    set -a
    # shellcheck disable=SC1091
    source "$ROOT/deploy/.env"
    set +a
  fi
  : "${MQTT_DEVICE_PASSWORD:?缺少 MQTT_DEVICE_PASSWORD；本机可 source deploy/.env，云端请 export}"

  mkdir -p "$LOG_DIR" "$RUN_DIR"
  export DEVICE_ID MODEL WOKWI_CLI UV_BIN WOKWI_DIAGRAM DEMO_POSTURE_INTERVAL
  export MQTT_HOST MQTT_PORT MQTT_TRANSPORT MQTT_WS_PATH MQTT_DEVICE_USERNAME
  export MQTT_DEVICE_PASSWORD

  nohup "$0" _loop >>"$LOG_DIR/demo.log" 2>&1 &
  echo $! >"$RUN_DIR/loop.pid"
  echo "[wokwi] started loop pid $(cat "$RUN_DIR/loop.pid")"
  echo "[wokwi] device=$DEVICE_ID model=$MODEL mqtt=$MQTT_HOST:$MQTT_PORT/$MQTT_TRANSPORT"
  echo "[wokwi] logs: $LOG_DIR/demo.log"
}

_loop() {
  local failures=0
  mkdir -p "$LOG_DIR"
  while true; do
    echo "[wokwi-loop] start $(date '+%F %T')"
    set +e
    "$WOKWI_CLI" "$DIR" \
      --timeout 0 \
      --scenario demo.scenario.yaml \
      --diagram-file "$WOKWI_DIAGRAM" \
      --quiet 2>&1 | tee -a "$LOG_DIR/wokwi-raw.log" | (
        cd "$DEVICE_SIM"
        "$UV_BIN" run sb-sim bridge \
          --device-id "$DEVICE_ID" \
          --model "$MODEL" \
          --source stdin \
          --no-presence \
          --demo-posture-interval "$DEMO_POSTURE_INTERVAL" \
          --heartbeat-interval 60 \
          --mqtt-host "$MQTT_HOST" \
          --mqtt-port "$MQTT_PORT" \
          --mqtt-username "$MQTT_DEVICE_USERNAME" \
          --mqtt-password-env MQTT_DEVICE_PASSWORD \
          --mqtt-transport "$MQTT_TRANSPORT" \
          --mqtt-ws-path "$MQTT_WS_PATH"
      )
    local status=${PIPESTATUS[0]}
    set -e
    if [[ "$status" -ne 0 ]]; then
      failures=$((failures + 1))
      echo "[wokwi-loop] pipeline failed (status $status), failure $failures/3"
    else
      failures=0
    fi
    if [[ "$failures" -ge 3 ]]; then
      echo "[wokwi-loop] stopped after repeated failures; check WOKWI_CLI_TOKEN / free-plan quota"
      exit 1
    fi
    echo "[wokwi-loop] pipeline exited, restarting in 2s"
    sleep 2
  done
}

stop() {
  if is_running; then
    kill "$(cat "$RUN_DIR/loop.pid")" 2>/dev/null || true
  fi
  pkill -f "wokwi-cli $DIR" 2>/dev/null || true
  pkill -f "sb-sim bridge --device-id $DEVICE_ID" 2>/dev/null || true
  rm -f "$RUN_DIR/loop.pid"
  echo "[wokwi] stopped"
}

status() {
  if is_running; then
    echo "loop:   running (pid $(cat "$RUN_DIR/loop.pid"))"
  else
    echo "loop:   stopped"
  fi
  pgrep -fl "wokwi-cli $DIR" | head -3 || true
  pgrep -fl "sb-sim bridge --device-id $DEVICE_ID" | head -3 || true
  if [[ -f "$LOG_DIR/wokwi-raw.log" ]]; then
    echo "--- last wokwi output ---"
    tail -6 "$LOG_DIR/wokwi-raw.log"
  fi
  if [[ -f "$LOG_DIR/demo.log" ]]; then
    echo "--- last log ---"
    tail -12 "$LOG_DIR/demo.log"
  fi
}

case "${1:-}" in
  start) start ;;
  _loop) _loop ;;
  stop) stop ;;
  status) status ;;
  build) build ;;
  setup) setup ;;
  logs) tail -f "$LOG_DIR/demo.log" ;;
  help|-h|--help) usage ;;
  *) usage; exit 2 ;;
esac
