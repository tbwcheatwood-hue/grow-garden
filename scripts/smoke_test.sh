#!/usr/bin/env bash
# G.R.O.W. headless smoke test: refresh imports and run the full unit test suite.
# Usage: scripts/smoke_test.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"

if [[ -n "${GROW_GODOT:-}" ]]; then
	read -r -a GODOT <<< "$GROW_GODOT"
elif [[ -x /snap/bin/godot-4 ]]; then
	GODOT=(/snap/bin/godot-4)
elif command -v godot4 >/dev/null 2>&1; then
	GODOT=(godot4)
elif command -v godot >/dev/null 2>&1; then
	GODOT=(godot)
else
	echo "Godot 4.8 was not found. Set GROW_GODOT." >&2
	exit 1
fi

# Use a disposable data folder unless the caller chose one, so tests never touch real garden records.
if [[ -z "${XDG_DATA_HOME:-}" ]]; then
	TEST_DATA="$(mktemp -d "${TMPDIR:-/tmp}/grow-test-data.XXXXXX")"
	export XDG_DATA_HOME="$TEST_DATA"
	trap 'rm -rf "$TEST_DATA"' EXIT
fi

echo "== Refreshing imports =="
"${GODOT[@]}" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
echo "== Running tests =="
"${GODOT[@]}" --headless --path "$ROOT" -s res://tests/run_tests.gd
