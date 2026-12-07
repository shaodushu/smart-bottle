#!/usr/bin/env bash
# 智能水杯硬件模拟实验室入口。
# 只在本机 loopback 上启动 Compose，不读取/打印 deploy/.env 里的密码。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ENV_FILE="$ROOT/deploy/.env"
COMPOSE=(docker compose -f "$ROOT/deploy/compose.yaml" -f "$ROOT/deploy/compose.lab.yaml" --env-file "$ENV_FILE")
SIM_DIR="$ROOT/tools/device_sim"

usage() {
  cat <<'EOF'
用法: lab.sh <command> [args]

  up                 起本机 Compose（127.0.0.1:8080/1883/3000），等待 healthy
  build              重建镜像后启动
  down               停止 Compose（保留数据卷）
  sim dock           启动 desk-dock-s3 虚拟设备（sim-dock-01；可加 --demo-events）
  sim base           启动 bottle-base-c3 虚拟设备（sim-base-01；可加 --demo-events）
  bridge [args...]   串口/文件/Wokwi/真板 JSON -> MQTT，参数原样传给 sb-sim bridge
  e2e [args...]      跑 scripts/e2e_ota.py（默认 host 127.0.0.1；可加 --model/--full）
  status             读取 retained 设备状态
  logs [service]     docker compose logs -f（默认 backend）
  posture            跑 posture_lab 单元测试
  help               显示本帮助
EOF
}

load_env() {
  if [[ ! -f "$ENV_FILE" ]]; then
    echo "缺少 $ENV_FILE；请先 cp deploy/.env.example deploy/.env 并填写" >&2
    exit 1
  fi
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
}

compose() {
  load_env
  # 本机 Docker Hub 不可达；实验室固定用本地已有的 daocloud 镜像。
  export NGINX_IMAGE="${NGINX_IMAGE:-docker.m.daocloud.io/library/nginx:alpine}"
  export MOSQUITTO_IMAGE="${MOSQUITTO_IMAGE:-docker.m.daocloud.io/library/eclipse-mosquitto:2}"
  "${COMPOSE[@]}" "$@"
}

wait_health() {
  local url="http://127.0.0.1:8080/healthz"
  for _ in $(seq 1 60); do
    if curl -fsS "$url" >/dev/null 2>&1; then
      echo "healthy: $url"
      return 0
    fi
    sleep 1
  done
  echo "健康检查超时: $url" >&2
  "${COMPOSE[@]}" ps >&2 || true
  return 1
}

cmd_up() {
  compose up -d
  wait_health
}

cmd_build() {
  compose up -d --build
  wait_health
}

cmd_down() {
  compose down
}

cmd_sim() {
  local target="${1:-}"
  shift || true
  load_env
  local common=(
    --mqtt-host 127.0.0.1 --mqtt-port 1883 --mqtt-username device
    --heartbeat-interval 5 --download-base-url http://127.0.0.1:8080
  )
  cd "$SIM_DIR"
  case "$target" in
    dock)
      exec uv run sb-sim run --device-id sim-dock-01 --model desk-dock-s3 \
        --firmware 1.0.0 --lab-telemetry all --lab-interval 5 \
        "${common[@]}" "$@"
      ;;
    base)
      exec uv run sb-sim run --device-id sim-base-01 --model bottle-base-c3 \
        --firmware 1.0.0 --lab-telemetry water --lab-interval 5 \
        --water-temp-c 25.0 --tds-ppm 138 --turbidity-ntu 0.8 --battery-pct 86 \
        "${common[@]}" "$@"
      ;;
    *)
      echo "用法: lab.sh sim dock|base [--demo-events ...]" >&2
      exit 2
      ;;
  esac
}

cmd_bridge() {
  load_env
  cd "$SIM_DIR"
  exec uv run sb-sim bridge "$@"
}

cmd_e2e() {
  load_env
  cd "$ROOT/server"
  MQTT_HOST=127.0.0.1 MQTT_PORT=1883 \
    uv run python ../scripts/e2e_ota.py --api-base http://127.0.0.1:8080 "$@"
}

cmd_status() {
  load_env
  if ! docker inspect sb-mosquitto >/dev/null 2>&1; then
    echo "sb-mosquitto 未运行；先执行 lab.sh up" >&2
    exit 1
  fi
  docker exec sb-mosquitto mosquitto_sub \
    -h 127.0.0.1 -u "${MQTT_USERNAME:-backend}" -P "${MQTT_PASSWORD:-}" \
    -t 'smartbottle/v1/devices/+/status' -v -W 2 || true
}

cmd_logs() {
  compose logs -f "${1:-backend}"
}

cmd_posture() {
  cd "$ROOT/tools/posture_lab"
  if [[ ! -x .venv/bin/python ]]; then
    echo "posture_lab venv 不存在；按 tools/posture_lab/README.md 安装" >&2
    exit 1
  fi
  .venv/bin/python -m pytest -q
}

case "${1:-help}" in
  up) cmd_up ;;
  build) cmd_build ;;
  down) cmd_down ;;
  sim) shift; cmd_sim "$@" ;;
  bridge) shift; cmd_bridge "$@" ;;
  e2e) shift; cmd_e2e "$@" ;;
  status) cmd_status ;;
  logs) shift; cmd_logs "$@" ;;
  posture) cmd_posture ;;
  help|-h|--help) usage ;;
  *) echo "未知命令: $1" >&2; usage; exit 2 ;;
esac
