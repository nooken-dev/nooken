#!/usr/bin/env bash
# Run the game logic regression suites against this checkout in scratch saves.
set -euo pipefail
umask 077

if [[ ${1:-} == --help ]]; then
  cat <<'EOF'
Usage: scripts/performance/checks.sh [suite ...]

Pass names like footpath or placement to select headless suites.
GODOT selects the executable. PUFFIN_CHECK_IMPORTS selects an imported Linux
island runtime with a matching bridge build. The runner refreshes asset imports
in its private copy. The default runtime is
${XDG_CACHE_HOME:-$HOME/.cache}/puffin/island. PUFFIN_CHECK_TIMEOUT defaults to
90 seconds per suite. The runner prints the directory that retains logs and
the TSV result table. It removes its runtime and disposable saves on exit.

Run rendered and hosted-app checks separately on a Linux Wayland desktop from
the same revision. Use an idle dedicated machine or a separate build cache.

  bash scripts/launch/linux.sh --test-graphics --fullscreen
  bash scripts/launch/linux.sh --walk --walk-long --walk-unlocked --walk-exclusive
  bash scripts/launch/linux.sh --walk --walk-long --walk-unlocked --walk-exclusive --walk-ultra
  bash scripts/launch/linux.sh --test-shortcuts --work-ultra
  bash scripts/launch/linux.sh --test-windows
  bash scripts/launch/linux.sh --test-niri
  bash scripts/launch/linux.sh --test-screen-layout
  bash scripts/launch/linux.sh --test-focus
  bash scripts/launch/linux.sh --test-pacing
  bash scripts/launch/linux.sh --test-typing
  bash scripts/launch/linux.sh --test-apps
  bash scripts/launch/linux.sh --test-gust
  bash scripts/launch/linux.sh --test-meeting

Use docs/LinuxPerformance.md and docs/Linux.md for dependencies and fixtures.
EOF
  exit 0
fi

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
defaults=(
  game_config ui_palette appearance window_layout plugins
  people seating footpath approach navigation worker_routes worker_jobs worker_attention crew_cast visitor_door
  placement builder_moves despawn vanish ecology trees
  seed debug_console services meeting_av
)
suites=("$@")
if (( ${#suites[@]} == 0 )); then suites=("${defaults[@]}"); fi
for suite in "${suites[@]}"; do
  if [[ ! $suite =~ ^[a-z][a-z_]*$ || ! -f "$repo/tests/game/${suite}_test.gd" ]]; then
    printf 'Unknown QA suite %s\n' "$suite" >&2
    exit 2
  fi
done

godot=${GODOT:-godot}
imports=${PUFFIN_CHECK_IMPORTS:-${XDG_CACHE_HOME:-$HOME/.cache}/puffin/island}
time_limit=${PUFFIN_CHECK_TIMEOUT:-90}
if ! command -v "$godot" >/dev/null; then
  printf 'Set GODOT to a Godot 4.8 Linux executable.\n' >&2
  exit 2
fi
if [[ ! -f "$imports/.godot/extension_list.cfg" || ! -f "$imports/bin/libgameos_bridge.so" ]]; then
  printf 'Set PUFFIN_CHECK_IMPORTS to an imported Linux island runtime. Checked %s\n' "$imports" >&2
  exit 2
fi
if [[ ! $time_limit =~ ^[1-9][0-9]*$ ]]; then
  printf 'Set PUFFIN_CHECK_TIMEOUT to a positive number of seconds.\n' >&2
  exit 2
fi

scratch=$(mktemp -d "${TMPDIR:-/tmp}/puffin-checks.XXXXXXXX")
trap 'rm -rf -- "$scratch/runtime" "$scratch/profiles"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
project="$scratch/runtime/game"
mkdir -p "$project" "$scratch/runtime/target/godot"
rsync -rt --exclude='/.godot/' --exclude='/bin/' --exclude='/game.local.toml' \
  --exclude='/config.d/*.local.toml' --exclude='/export_credentials.cfg' \
  --exclude='/export_presets.cfg' --exclude='/plugins/external/' --exclude='/qa/' "$repo/game/" "$project/"
bash "$repo/scripts/stage-extras.sh" "$project" "${PUFFIN_EXTERNAL_PLUGINS:-all}" 1
cp -a --reflink=auto "$imports/.godot" "$imports/bin" "$project/"
printf '[game.session]\nagent_tools_enabled = false\n' > "$scratch/runtime/agent-tools.toml"

export PUFFIN_GAME_CONFIG_SOURCE="$project/game.toml"
export PUFFIN_CODEX_EVENTS=0 PUFFIN_OPENCODE_EVENTS=0 PUFFIN_T3_EVENTS=0
unset PUFFIN_TERMINAL_LOG PUFFIN_WAYLAND_QA PUFFIN_USERDIR

printf 'QA logs are in %s\n' "$scratch"

run_godot() {
  local profile=$1
  shift
  mkdir -p "$profile"/{run,cache,data,config,state,saves,home}
  cp -- "$scratch/runtime/agent-tools.toml" "$profile/game.local.toml"
  env XDG_DATA_HOME="$profile/data" XDG_CONFIG_HOME="$profile/config" \
    XDG_CACHE_HOME="$profile/cache" XDG_STATE_HOME="$profile/state" \
    XDG_RUNTIME_DIR="$profile/run" PUFFIN_QA_PROFILES="$profile/saves" \
    PUFFIN_WORKSPACE_QA="$profile" PUFFIN_PROJECT="$profile/home" \
    PUFFIN_GAME_CONFIG="$profile/game.local.toml" \
    timeout --kill-after=5 "$time_limit" "$godot" --headless --audio-driver Dummy \
    --path "$project" "$@"
}

if ! run_godot "$scratch/profiles/import" --import > "$scratch/import.log" 2>&1 ||
   grep -qE '^(SCRIPT ERROR|ERROR):' "$scratch/import.log"; then
  printf 'Asset import failed. See %s\n' "$scratch/import.log" >&2
  exit 1
fi

printf 'suite\tresult\texit_code\tduration_s\n' > "$scratch/results.tsv"
errors=0
for suite in "${suites[@]}"; do
  log="$scratch/$suite.log"
  start=$SECONDS
  status=0
  run_godot "$scratch/profiles/$suite" --script "res://qa/${suite}_test.gd" > "$log" 2>&1 || status=$?
  result=PASS
  # A GDScript error can leave the process exit status at zero.
  if (( status == 124 )); then
    result=TIMEOUT
  elif (( status != 0 )) || grep -qE '^(SCRIPT ERROR:|FAIL(ED)?[[:space:]:])' "$log"; then
    result=FAIL
  fi
  if [[ $result != PASS ]]; then (( errors += 1 )); fi
  printf '%s\t%s\t%s\t%s\n' "$suite" "$result" "$status" "$((SECONDS-start))" \
    | tee -a "$scratch/results.tsv"
done
printf 'Completed %s suites with %s failures.\n' "${#suites[@]}" "$errors"
(( errors == 0 ))
