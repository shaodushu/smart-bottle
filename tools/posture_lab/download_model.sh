#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODEL="$ROOT/models/pose_landmarker_lite.task"
URL="https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task"
EXPECTED="59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a"

mkdir -p "$ROOT/models"

if [[ -f "$MODEL" ]]; then
  actual="$(shasum -a 256 "$MODEL" | awk '{print $1}')"
  if [[ "$actual" == "$EXPECTED" ]]; then
    echo "model already present: $MODEL"
    exit 0
  fi
  echo "existing model hash mismatch, re-downloading"
  rm -f "$MODEL"
fi

echo "downloading $URL"
curl -L --fail --retry 3 --progress-bar -o "$MODEL" "$URL"

actual="$(shasum -a 256 "$MODEL" | awk '{print $1}')"
if [[ "$actual" != "$EXPECTED" ]]; then
  echo "SHA256 mismatch: got $actual" >&2
  rm -f "$MODEL"
  exit 1
fi

echo "model OK: $MODEL"
