#!/usr/bin/env bash
# Run the stress scenarios against a prepared native Linux runtime.
set -euo pipefail
umask 077

if [[ ${1:-} == --help ]]; then
  cat <<'HELP'
Usage: scripts/performance/run.sh RUNTIME RESULTS [Godot options ...]

RUNTIME is an imported Puffin Bay release with island/ and the native bridge.
GODOT selects the engine binary. PUFFIN_COMPOSITOR_LIBRARY selects the Wayland
library for hosted browser cases. The defaults beside island/ are godot-4.8
and libpuffin_wayland.so. Run from a native Wayland session. The game uses a
new save and new application profiles under RESULTS, which must be unused.

PUFFIN_PERF_CASES is a comma-separated list. The default covers four graphics
presets, furnished and crowded walks, rain, crew, building and a room.
Select room_idle_ultra or outdoor_idle_ultra to measure stationary viewport draws.
PUFFIN_PERF_SECONDS defaults to 12 seconds per case after warm-up.
PUFFIN_PERF_VSYNC=1 measures synchronized rendering.
PUFFIN_PERF_CINEMATIC=0 or 1 forces the effect for Ultra on the same routes.
PUFFIN_PERF_FOCUS=0 or 1 forces distance blur while comparing Cinematic.
On a real display the fixture reports post-draw intervals at least 1.5 refresh periods long.
PUFFIN_PERF_GATE can hold a booted run until an external load creates the given
absolute file. The gate times out after two minutes.
PUFFIN_PERF_SCRIPTS=1 enables Godot's GDScript profiler.
PUFFIN_PERF_BROWSER_URL supplies the loopback dashboard for browser_ultra
and focus_ultra. Start browser_load.py --serve-only --tabs 3 first.
Pass --gpu-profile after RESULTS to print GPU pass timings.
HELP
  exit 0
fi
if (( $# < 2 )); then
  printf '%s\n' 'Expected an imported runtime and a new results directory. See --help.' >&2
  exit 2
fi

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
runtime=$(realpath -- "$1")
project="$runtime/island"
if [[ ! -f "$project/project.godot" ]]; then project="$runtime/game"; fi
mkdir -- "$2"
results=$(realpath -- "$2")
shift 2
godot=${GODOT:-$runtime/godot-4.8}
compositor=${PUFFIN_COMPOSITOR_LIBRARY:-$runtime/libpuffin_wayland.so}
if [[ ! -s "$project/.godot/extension_list.cfg" || ! -s "$project/bin/libgameos_bridge.so" ]]; then
  printf 'Missing asset imports or Linux bridge in %s.\n' "$runtime" >&2
  exit 2
fi
if ! command -v "$godot" >/dev/null; then
  printf '%s\n' 'Set GODOT to an installed Linux Godot 4.8 executable.' >&2
  exit 2
fi

export XDG_DATA_HOME="$results/data" XDG_CONFIG_HOME="$results/config"
export XDG_CACHE_HOME="$results/cache" XDG_STATE_HOME="$results/state"
export PUFFIN_QA_PROFILES="$results/profiles" PUFFIN_PROJECT="$results/project"
export PUFFIN_GAME_CONFIG_SOURCE="$project/game.toml"
export PUFFIN_GAME_CONFIG="$results/qa.toml"
export PUFFIN_COMPOSITOR_LIBRARY="$compositor"
export PUFFIN_CODEX_EVENTS=0 PUFFIN_OPENCODE_EVENTS=0 PUFFIN_T3_EVENTS=0
unset PUFFIN_TERMINAL_LOG PUFFIN_USERDIR PUFFIN_FIREFOX_PROFILE
mkdir -p "$PUFFIN_QA_PROFILES" "$PUFFIN_PROJECT"
printf '[game.session]\nagent_tools_enabled = false\n[preferences.world]\nlighting = "Day"\n' > "$PUFFIN_GAME_CONFIG"

# Use the exact fixture from this checkout with both imported revisions.
fixture="$repo/tests/game/performance_stress.gd"
if [[ ! -s "$project/qa/ui_test.gd" ]]; then
  scratch=$(mktemp -d "$results/runtime.XXXXXXXX")
  trap 'rm -rf -- "$scratch"' EXIT
  rsync -a --exclude='/qa' "$project/" "$scratch/game/"
  project="$scratch/game"
  mkdir -p "$project/qa" "$scratch/target/godot"
  rsync -rt "$repo/tests/game/" "$project/qa/"
fi
profile=()
if [[ ${PUFFIN_PERF_SCRIPTS:-0} == 1 ]]; then profile=(--debug --ignore-error-breaks); fi
timeout --kill-after=5 "${PUFFIN_PERF_TIMEOUT:-2700}" "$godot" --path "$project" \
  --windowed --resolution 1920x1080 --display-driver wayland --audio-driver Dummy \
  --rendering-method forward_plus --rendering-driver vulkan --max-fps 0 \
  "${profile[@]}" "$@" --script "$fixture" -- --desktop-lab |& tee "$results/game.log"
if grep -qE '^(SCRIPT ERROR:|FAIL )' "$results/game.log" || ! grep -q '^QA checks .* issues 0$' "$results/game.log"; then
  exit 1
fi
