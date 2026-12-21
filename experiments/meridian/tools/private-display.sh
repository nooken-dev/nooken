#!/usr/bin/env bash
# A disposable, private Wayland display. Never inject into the login session.
set -euo pipefail
umask 077
runtime=$(mktemp -d /tmp/meridian-qa.XXXXXXXX)
export XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=preview
unset DISPLAY WAYLAND_SOCKET XAUTHORITY
export MERIDIAN_CACHE="${MERIDIAN_CACHE:-$HOME/.cache/meridian-lab}"
export MERIDIAN_DATA="${MERIDIAN_DATA:-$MERIDIAN_CACHE/profile}"
weston="${MERIDIAN_WESTON:-$HOME/.cache/puffin/qa-weston/unpack/usr}"
lib="$weston/lib/x86_64-linux-gnu"
args=(--no-config --backend=headless --renderer=pixman --socket="$WAYLAND_DISPLAY" --width=4096 --height=2400 --idle-time=0)
if [[ -x "$weston/bin/weston" && -d "$lib/libweston-13" ]]; then
  env LD_LIBRARY_PATH="$lib:$lib/weston" WESTON_DATA_DIR="$weston/share/weston" \
    WESTON_MODULE_MAP="headless-backend.so=$lib/libweston-13/headless-backend.so;desktop-shell.so=$lib/weston/desktop-shell.so;weston-desktop-shell=$weston/libexec/weston-desktop-shell;weston-keyboard=$weston/libexec/weston-keyboard" \
    "$weston/bin/weston" "${args[@]}" >"$runtime/display.log" 2>&1 &
else
  command -v weston >/dev/null || { echo "Install Weston or set MERIDIAN_WESTON" >&2; exit 1; }
  weston "${args[@]}" >"$runtime/display.log" 2>&1 &
fi
compositor=$!
cleanup() {
  if kill -0 "$compositor" 2>/dev/null; then
    kill -TERM "$compositor" || :
    wait "$compositor" || :
  fi
  if [[ "$runtime" == /tmp/meridian-qa.???????? && -d "$runtime" && ! -L "$runtime" && -O "$runtime" ]]; then
    rm -rf -- "$runtime"
  fi
}
trap cleanup EXIT
for _ in {1..120}; do
  [[ ! -S "$runtime/$WAYLAND_DISPLAY" ]] || break
  kill -0 "$compositor" 2>/dev/null || { cat "$runtime/display.log"; exit 1; }
  sleep 0.04
done
[[ -S "$runtime/$WAYLAND_DISPLAY" ]] || exit 1
cd "$(dirname "$0")/.."
if [[ "${1:-}" == "--baseline" ]]; then
  shift
  # Only the disposable copy is writable by this test. Use an existing,
  # already-imported Linux build and its bridge, never restart the live game.
  cache="${PUFFIN_ENGINE_CACHE:-$HOME/.cache/puffin}"
  game="$runtime/control"
  [[ -s "$cache/island/bin/libgameos_bridge.so" ]] || exit 2
  cp -a --reflink=auto "$cache/island" "$game"
  [[ ! -L "$game/qa" ]] || exit 2
  if [[ ! -s "$game/qa/high_refresh.gd" ]]; then
    mkdir -p "$game/qa"
    rsync -rt ../../tests/game/ "$game/qa/"
  fi
  cp tools/baseline.gd "$game/qa/"
  export PUFFIN_WAYLAND_QA="$runtime/profile" PUFFIN_PROJECT="$runtime/work"
  export XDG_CONFIG_HOME="$runtime/config" XDG_DATA_HOME="$runtime/data" XDG_CACHE_HOME="$runtime/cache" XDG_STATE_HOME="$runtime/state"
  export PUFFIN_CODEX_EVENTS=0 PUFFIN_OPENCODE_EVENTS=0 PUFFIN_COMPOSITOR_LIBRARY="$cache/compositor/libpuffin_wayland.so"
  mkdir -p "$PUFFIN_WAYLAND_QA" "$PUFFIN_PROJECT" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
  icd="$cache/dzn/local/share/vulkan/icd.d/dzn_icd.x86_64.json"
  if [[ -e /dev/dxg && -s "$icd" ]]; then
    export VK_DRIVER_FILES="$icd" PUFFIN_DOZEN=1 PUFFIN_WSLG=1 PUFFIN_DZN_FAST_PRESENT=1
  fi
  "${GODOT:-$cache/wayland-engine/godot-4.8}" --path "$game" --script res://qa/baseline.gd \
    --display-driver wayland --audio-driver Dummy --rendering-driver vulkan --rendering-method forward_plus \
    "$@" -- --desktop-lab
else
  bash run.sh --qa --audio-driver Dummy "$@"
fi
