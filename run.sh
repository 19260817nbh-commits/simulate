#!/usr/bin/env bash
# 启动 rm_aim_sim 仿真器（Ubuntu）
# 用法：
#   ./run.sh -- --jnu-aim            # 启动并自动拉起 JNU 自瞄进程
#   ./run.sh -- --jnu-aim --no-fire  # 启动并自动拉起 JNU 自瞄（仅瞄准禁射）
#   ./run.sh -- --remote             # 启动并开启外部 IPC（等待手动启动 sim_mpc）
set -euo pipefail

SIM_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SIM_GODOT="${GODOT_BIN:-}"

if [[ -z "$SIM_GODOT" ]]; then
  for candidate in /opt/godot/godot godot godot4 "$SIM_DIR/.tools/godot"; do
    if command -v "$candidate" >/dev/null 2>&1; then
      SIM_GODOT="$(command -v "$candidate")"
      break
    elif [[ -x "$candidate" ]]; then
      SIM_GODOT="$candidate"
      break
    fi
  done
fi

if [[ -z "$SIM_GODOT" || ! -x "$SIM_GODOT" ]]; then
  printf '%s\n' "Godot not found. Set GODOT_BIN=/opt/godot/godot or run ../tools/linux/install_deps.sh" >&2
  exit 1
fi

exec "$SIM_GODOT" --path "$SIM_DIR" "$@"
