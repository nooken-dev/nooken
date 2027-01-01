#!/usr/bin/env bash
# Build, check and run the White Sandbox from the Linux checkout.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
repo=$PWD
cache="${NOOKEN_SANDBOX_DEV_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/nooken/white-sandbox-dev}"
build="$cache/build"
player="${NOOKEN_PLAYER_HOME:-$HOME/.local/opt/nooken/player}"
engine="${GODOT:-$player/current/build/engine/godot}"

usage() {
  cat <<'HELP'
Usage: scripts/launch/sandbox-dev.sh <command> [arguments]

  prepare                       Prepare the cached Linux QA build
  check [--reuse] [suite ...]     Build and run sandbox suites in disposable profiles
  guide [arguments]             Regenerate and check the hub guide, or pass guide options
  play [arguments]              Start the normal White Sandbox in Wayland or WSLg
  exec <command> [arguments]    Run a Linux command from the game checkout

The default checks are sandbox, sandbox_contrast, and localization.
Set GODOT to use a particular Linux Godot executable.
HELP
}

use_engine() {
  if ! command -v "$engine" >/dev/null; then
    engine=$(command -v godot || :)
  fi
  [[ -n $engine ]] || { echo "Set GODOT to a Linux Godot executable." >&2; exit 2; }
  export GODOT="$engine"
}

prepare() {
  use_engine
  mkdir -p "$cache"
  if ! NOOKEN_PLAYER_BUILD="$build" NOOKEN_PLAYER_PREPARED=0 NOOKEN_STAGE_QA=1 \
    XDG_CONFIG_HOME="$cache/import/config" XDG_DATA_HOME="$cache/import/data" \
    XDG_STATE_HOME="$cache/import/state" \
    bash scripts/launch/linux.sh --white-sandbox --prepare >"$cache/prepare.log" 2>&1; then
    tail -n 65 "$cache/prepare.log" >&2
    exit 1
  fi
  printf 'Sandbox QA build ready in %s\n' "$build"
}

check() {
  local reuse=0
  if [[ ${1:-} == --reuse ]]; then reuse=1; shift; fi
  if (( !reuse )); then prepare; else use_engine; fi
  [[ -f $build/island/project.godot ]] || { echo "Run prepare first." >&2; exit 2; }
  if (( $# == 0 )); then set -- sandbox sandbox_contrast localization; fi
  local run suite group log
  local -a entry
  run=$(mktemp -d "$cache/check.XXXXXXXX")
  printf 'Sandbox QA logs in %s\n' "$run"
  for suite in "$@"; do
    [[ $suite =~ ^[a-z][a-z_0-9]*$ && -f "$build/island/qa/${suite}_test.gd" ]] || {
      echo "Unknown game test suite: $suite" >&2
      exit 2
    }
    group="$run/$suite"
    log="$group/run.log"
    mkdir -p "$group"/{profiles,data,config,state}
    entry=()
    if [[ $suite == sandbox ]]; then entry=(-- --white-sandbox); fi
    if ! NOOKEN_QA_PROFILES="$group/profiles" NOOKEN_COMPOSITOR_LIBRARY="$build/compositor/libnooken_wayland.so" \
      XDG_DATA_HOME="$group/data" XDG_CONFIG_HOME="$group/config" XDG_STATE_HOME="$group/state" \
      "$engine" --headless --path "$build/island" --audio-driver Dummy \
      --script "res://qa/${suite}_test.gd" "${entry[@]}" >"$log" 2>&1; then
      tail -n 65 "$log" >&2
      exit 1
    fi
    if grep -qE '^(SCRIPT ERROR|SHADER ERROR|FAIL )' "$log"; then
      grep -E '^(SCRIPT ERROR|SHADER ERROR|FAIL )' "$log" >&2
      exit 1
    fi
    printf '%s · %s\n' "$suite" "$(tail -n 1 "$log")"
  done
}

guide() {
  local hub
  hub=$(git rev-parse --show-superproject-working-tree)
  [[ -n $hub && -f $hub/scripts/ui_guide.py ]] || {
    echo "Open this game from its nooken-hub checkout to build the guide." >&2
    exit 2
  }
  cd -- "$hub"
  if (( $# )); then
    exec python3 scripts/ui_guide.py "$@"
  fi
  python3 scripts/ui_guide.py
  python3 scripts/ui_guide.py --check
}

command="${1:---help}"
if (( $# )); then shift; fi
case "$command" in
  prepare) prepare "$@" ;;
  check) check "$@" ;;
  guide) guide "$@" ;;
  play) exec bash scripts/launch/linux.sh --white-sandbox "$@" ;;
  exec) (( $# )) || { usage >&2; exit 2; }; exec "$@" ;;
  -h|--help|help) usage ;;
  *) usage >&2; exit 2 ;;
esac
