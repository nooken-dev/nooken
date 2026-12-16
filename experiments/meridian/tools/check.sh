#!/usr/bin/env bash
# Headless asset checks plus native Wayland tests on a private Weston display.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export MERIDIAN_CACHE="${MERIDIAN_CACHE:-$HOME/.cache/meridian-lab}"
godot="${GODOT:-${PUFFIN_ENGINE_CACHE:-$HOME/.cache/puffin}/wayland-engine/godot-4.8}"
if [[ ! -x "$godot" ]]; then godot=$(command -v godot || :); fi
[[ -x "$godot" ]] || { echo "Set GODOT to Godot 4.8" >&2; exit 1; }
export GODOT="$godot"
logs="$MERIDIAN_CACHE/checks"
mkdir -p "$logs"
verify() {
  local name=$1
  shift
  local log="$logs/$name.log"
  if ! timeout -k 6 150 "$@" > "$log" 2>&1 ||
       grep -Eq '^(ERROR:|SCRIPT ERROR:|SHADER ERROR:|FAIL )' "$log"; then
    tail -42 "$log" >&2
    echo "Check failed in $log" >&2
    exit 1
  fi
  tail -2 "$log"
}

bash run.sh --qa --prepare
for model in surveyor observatory canopy atelier; do
  verify "$model" env XDG_DATA_HOME="$MERIDIAN_CACHE/qa/profile/data" \
    "$godot" --headless --fixed-fps 60 --path "$MERIDIAN_CACHE/runtime" --script "$PWD/tools/$model/check.gd"
done
verify workspaces bash tools/private-display.sh --resolution 1600x940 --gpu-index "${GPU:-0}" -- --workspaces
verify route bash tools/private-display.sh --resolution 1600x940 --gpu-index "${GPU:-0}" -- --route
for size in ${SIZES:-1280x720 3840x1600 1600x940}; do
  [[ "$size" =~ ^[0-9]+x[0-9]+$ ]] || exit 2
  verify "desk-$size" bash tools/private-display.sh --resolution "$size" --gpu-index "${GPU:-0}" -- --exercise
done
echo "Logs in $logs and captures in $MERIDIAN_CACHE/qa"
