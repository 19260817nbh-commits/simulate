#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/env.sh"
if [[ ! -x "$GODOT_BIN" ]]; then unset GODOT_BIN; fi
python3 "$(dirname -- "${BASH_SOURCE[0]}")/aimbot_connection.py"
EXTRA_ARGS=(--jnu-aim)
if [[ "${FIRE:-0}" == 0 ]]; then EXTRA_ARGS+=(--no-fire); fi
exec bash "$SIM_PROJECT_DIR/run.sh" -- "${EXTRA_ARGS[@]}" "$@"
