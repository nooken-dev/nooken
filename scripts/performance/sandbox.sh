#!/usr/bin/env bash
# Render the same performance fixture against separately imported Linux builds.
set -euo pipefail
umask 077

usage() {
  cat <<'HELP'
Usage: scripts/performance/sandbox.sh RUNTIME RESULTS

RUNTIME is a prepared Linux build with island/ and its native libraries.
RESULTS must be a new directory. Run in the physical Wayland session for
display and power comparisons. GODOT selects the Godot 4.8 executable.

NOOKEN_SANDBOX_PERF_SCENE=auto|island|sandbox defaults to auto.
NOOKEN_SANDBOX_PERF_CASES=idle,orbit,projector selects the workload.
The default includes projector when the staged scene supports the band.
NOOKEN_SANDBOX_PERF_MODE=normal|capped|uncapped defaults to normal.
Capped uses NOOKEN_SANDBOX_PERF_FPS (60 by default). Uncapped defaults to orbit.
Check uncapped_settings in the case output for driver VSync fallback.
Normal preserves the scene's VSync, battery, and idle pacing policies.
NOOKEN_SANDBOX_PERF_SECONDS and NOOKEN_SANDBOX_PERF_WARMUP default to 30 and 8.
NOOKEN_SANDBOX_PERF_SIZE defaults to 1920x1080. Use
NOOKEN_SANDBOX_PERF_EXPECT_SIZE to require the actual mapped size.
NOOKEN_SANDBOX_PERF_WINDOW=windowed|fullscreen defaults to windowed.
NOOKEN_SANDBOX_PERF_GPU chooses a Godot GPU index when set.
NOOKEN_SANDBOX_PERF_RENDERER=gl_compatibility is for GL diagnostics.
NOOKEN_SANDBOX_PERF_ALLOW_SOFTWARE=1 permits a software adapter for diagnostics.
NOOKEN_SANDBOX_PERF_TIMINGS=0 turns off viewport GPU and CPU timing queries.
NOOKEN_SANDBOX_PERF_CAPTURE=1 saves a full viewport PNG after each sample.
NOOKEN_SANDBOX_PERF_REVISION records a revision for a build without .revision.
NOOKEN_GAME_CONFIG, when set, is copied as an additional settings override.
The fixture never starts an external browser. Projector playback and its
texture come from a generated in-game fixture.

Read SANDBOX_PERF_ENV, SANDBOX_PERF_BEGIN, and SANDBOX_PERF_CASE JSON in game.log.
The draw intervals are measured in Godot, before compositor presentation.
HELP
}

if [[ ${1:-} == --help ]]; then usage; exit 0; fi
if (( $# != 2 )); then usage >&2; exit 2; fi
if [[ -z ${WAYLAND_DISPLAY:-} || -z ${XDG_RUNTIME_DIR:-} ]]; then
  echo 'Run inside a Wayland desktop.' >&2
  exit 2
fi

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
fixture="$repo/tests/game/sandbox_performance.gd"
runtime=$(realpath -e -- "$1")
project="$runtime/island"
if [[ ! -f $project/project.godot ]]; then project="$runtime/game"; fi
if [[ ! -f $project/project.godot || ! -s $project/.godot/extension_list.cfg ||
      ! -s $project/bin/libgameos_bridge.so ]]; then
  echo "Missing project, imports or Linux bridge in $runtime." >&2
  exit 2
fi

compositor="$runtime/compositor/libnooken_wayland.so"
if [[ ! -s $compositor ]]; then compositor="$runtime/libnooken_wayland.so"; fi
compositor=${NOOKEN_COMPOSITOR_LIBRARY:-$compositor}
if [[ ! -s $compositor ]]; then
  echo 'Set NOOKEN_COMPOSITOR_LIBRARY to the staged Wayland library.' >&2
  exit 2
fi
compositor=$(realpath -e -- "$compositor")

godot="$runtime/engine/godot"
if [[ ! -x $godot ]]; then godot="$runtime/godot-4.8"; fi
if [[ ! -x $godot ]]; then godot=godot; fi
if ! godot=$(command -v -- "${GODOT:-$godot}"); then
  echo 'Set GODOT to the Linux Godot 4.8 executable.' >&2
  exit 2
fi
godot=$(realpath -e -- "$godot")

scene=${NOOKEN_SANDBOX_PERF_SCENE:-auto}
if [[ $scene == auto ]]; then
  scene=island
  if [[ -f $project/sandbox/sandbox.tscn ]]; then scene=sandbox; fi
fi
scene_args=(--desktop-lab)
case "$scene" in
  island) ;;
  sandbox) scene_args+=(--white-sandbox) ;;
  *) echo 'Set NOOKEN_SANDBOX_PERF_SCENE to auto, island or sandbox.' >&2; exit 2 ;;
esac

mode=${NOOKEN_SANDBOX_PERF_MODE:-normal}
fps=${NOOKEN_SANDBOX_PERF_FPS:-60}
if [[ ! $fps =~ ^[1-9][0-9]{0,2}$ ]] || (( fps > 240 )); then
  echo 'Set NOOKEN_SANDBOX_PERF_FPS to an integer from 1 to 240.' >&2
  exit 2
fi
pace=()
case "$mode" in
  normal) ;;
  capped) pace+=(--max-fps "$fps") ;;
  uncapped) pace+=(--max-fps 0 --disable-vsync) ;;
  *) echo 'Set NOOKEN_SANDBOX_PERF_MODE to normal, capped or uncapped.' >&2; exit 2 ;;
esac

renderer=${NOOKEN_SANDBOX_PERF_RENDERER:-forward_plus}
case "$renderer" in
  forward_plus) driver=vulkan ;;
  gl_compatibility) driver=opengl3 ;;
  *) echo 'Set NOOKEN_SANDBOX_PERF_RENDERER to forward_plus or gl_compatibility.' >&2; exit 2 ;;
esac
gpu=()
if [[ -n ${NOOKEN_SANDBOX_PERF_GPU:-} ]]; then gpu=(--gpu-index "$NOOKEN_SANDBOX_PERF_GPU"); fi
size=${NOOKEN_SANDBOX_PERF_SIZE:-1920x1080}
if [[ ! $size =~ ^[1-9][0-9]{2,4}x[1-9][0-9]{2,4}$ ||
      ! ${NOOKEN_SANDBOX_PERF_EXPECT_SIZE:-$size} =~ ^[1-9][0-9]{2,4}x[1-9][0-9]{2,4}$ ]]; then
  echo 'Use a viewport size such as 1920x1080.' >&2
  exit 2
fi
window=${NOOKEN_SANDBOX_PERF_WINDOW:-windowed}
case "$window" in
  windowed|fullscreen) ;;
  *) echo 'Set NOOKEN_SANDBOX_PERF_WINDOW to windowed or fullscreen.' >&2; exit 2 ;;
esac

override=${NOOKEN_GAME_CONFIG:-}
if [[ -n $override && ! -r $override ]]; then
  echo "Cannot read settings override $override." >&2
  exit 2
fi
revision=${NOOKEN_SANDBOX_PERF_REVISION:-}
for manifest in "$runtime/.revision" "$runtime/../.revision"; do
  if [[ -z $revision && -s $manifest ]]; then revision=$(head -n 1 -- "$manifest"); fi
done

mkdir -- "$2"
results=$(realpath -e -- "$2")
scratch=$(mktemp -d "$results/runtime.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

# Keep shader and native session caches outside the input runtime.
mkdir -p "$scratch/island"
rsync -a --exclude='/qa/' --exclude='/.godot/shader_cache/' \
  --exclude='/game.local.toml' --exclude='/config.d/*.local.toml' \
  --exclude='/export_credentials.cfg' "$project/" "$scratch/island/"

export XDG_DATA_HOME="$results/data" XDG_CONFIG_HOME="$results/config"
export XDG_CACHE_HOME="$results/cache" XDG_STATE_HOME="$results/state"
export NOOKEN_QA_PROFILES="$results/profiles" NOOKEN_WORKSPACE_QA="$results/workspace"
export NOOKEN_PROJECT="$results/project" NOOKEN_FIREFOX_PROFILE="$results/firefox"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" \
  "$NOOKEN_QA_PROFILES" "$NOOKEN_WORKSPACE_QA" "$NOOKEN_PROJECT" "$NOOKEN_FIREFOX_PROFILE"

export NOOKEN_COMPOSITOR_LIBRARY="$compositor"
export NOOKEN_GAME_CONFIG_SOURCE="$scratch/island/game.toml"
export NOOKEN_GAME_CONFIG="$results/game.local.toml"
export NOOKEN_PLAYER_READY="$results/ready" NOOKEN_BUILD_REVISION="$revision"
export NOOKEN_CODEX_EVENTS=0 NOOKEN_OPENCODE_EVENTS=0 NOOKEN_T3_EVENTS=0 NOOKEN_CLAUDE_EVENTS=0
export NOOKEN_SANDBOX_PERF_SCENE="$scene" NOOKEN_SANDBOX_PERF_MODE="$mode"
export NOOKEN_SANDBOX_PERF_WINDOW="$window" NOOKEN_SANDBOX_PERF_RESULT="$results"
unset NOOKEN_USERDIR NOOKEN_WAYLAND_QA NOOKEN_UPDATE_SCRIPT NOOKEN_TERMINAL_LOG NOOKEN_OUTPUTS_STATE
if [[ -e /dev/dxg && -d /mnt/wslg ]]; then export NOOKEN_WSLG=1; fi

source "$repo/scripts/launch/wayland-engine.sh"
nooken_export_engine_features "$godot"

# Stock rendering and game settings still come from the measured revision.
mkdir -p "$scratch/island/config.d"
{
  printf '[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n'
  printf '[preferences.world]\nlighting = "Day"\n'
  case "$mode" in
    capped) printf '[preferences.display]\nframe_limit = %s\nvsync = "on"\nbattery_saver = false\n' "$fps" ;;
    uncapped) printf '[preferences.display]\nframe_limit = 0\nvsync = "off"\nbattery_saver = false\n' ;;
  esac
} > "$scratch/island/config.d/zz-sandbox-performance.toml"
if [[ -n $override ]]; then cp -- "$override" "$NOOKEN_GAME_CONFIG"; fi

printf 'Runtime %s\nEngine %s\nFixture ' "$runtime" "$godot" | tee "$results/game.log"
sha256sum -- "$fixture" | tee -a "$results/game.log"
timeout --kill-after=5 "${NOOKEN_SANDBOX_PERF_TIMEOUT:-7200}" "$godot" \
  --path "$scratch/island" --windowed --resolution "$size" --display-driver wayland \
  --audio-driver Dummy --rendering-method "$renderer" --rendering-driver "$driver" \
  "${pace[@]}" "${gpu[@]}" --script "$fixture" -- "${scene_args[@]}" |& tee -a "$results/game.log"
if grep -qE '^(SCRIPT ERROR:|SHADER ERROR:|SANDBOX_PERF_ERROR )' "$results/game.log" ||
   ! grep -q '^SANDBOX_PERF_DONE ' "$results/game.log"; then
  exit 1
fi
