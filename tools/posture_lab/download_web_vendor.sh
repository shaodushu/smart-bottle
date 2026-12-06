#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="1.3.0"
TARBALL_URL="https://registry.npmjs.org/@mediapipe/tasks-vision/-/tasks-vision-${VERSION}.tgz"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$ROOT/web_vendor/wasm"
echo "downloading $TARBALL_URL"
curl -L --fail --retry 3 --http1.1 -o "$TMP/tasks-vision.tgz" "$TARBALL_URL"
tar -xzf "$TMP/tasks-vision.tgz" -C "$TMP"

cp "$TMP/package/vision_bundle.mjs" "$ROOT/web_vendor/"
for file in \
  vision_wasm_internal.js \
  vision_wasm_internal.wasm \
  vision_wasm_module_internal.js \
  vision_wasm_module_internal.wasm
do
  cp "$TMP/package/wasm/$file" "$ROOT/web_vendor/wasm/"
done

echo "web vendor ready: $ROOT/web_vendor"
