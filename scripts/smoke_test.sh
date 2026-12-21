#!/usr/bin/env bash
set -euo pipefail

GODOT_BIN="${GROW_GODOT:-/snap/bin/godot-4}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ ! -x "${GODOT_BIN}" ]; then
  echo "Godot binary not found: ${GODOT_BIN}" >&2
  exit 1
fi

"${GODOT_BIN}" \
  --project="${PROJECT_DIR}" \
  --allow-fetching-web-content \
  --headless=1 \
  --no-window=1 \
  --audio-driver=Disabled \
  --rendering-driver=vulkan \
  --main-room-scene="res://tests/smoke.tscn" \
  --data-dir="${PROJECT_DIR}/user/temp/smoke"
