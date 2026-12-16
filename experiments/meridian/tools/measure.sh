#!/usr/bin/env bash
# A clean local lab. One case runs at a time, with its own logs and profiles.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
out="${1:-$(mktemp -d /tmp/meridian-samples.XXXXXXXX)}"
mkdir -p "$out"
out=$(realpath "$out")
export MERIDIAN_CACHE="${MERIDIAN_CACHE:-$HOME/.cache/meridian-lab}"
rounds=${ROUNDS:-3}
integrated=${INTEGRATED_GPU:-1}
fast=${DISCRETE_GPU:-0}
[[ "$rounds" =~ ^[1-9][0-9]*$ ]] || exit 2
echo "Results in $out"

run() {
  local name=$1 gpu=$2 size=$3
  shift 3
  local log="$out/round-$r-$name-$size.log"
  local before=()
  if [[ $name == original ]]; then before=(--baseline); fi
  if [[ -e "$log" ]]; then
    if [[ -e "$log.ok" ]]; then return; fi
    echo "An incomplete run exists at $log. Move it aside before resuming." >&2
    exit 2
  fi
  echo "Round $r  $name  $size"
  if ! timeout -k 5 180 ./tools/private-display.sh "${before[@]}" --resolution "$size" --gpu-index "$gpu" "$@" >"$log" 2>&1 ||
      grep -Eq '^(ERROR:|SCRIPT ERROR:|SHADER ERROR:|FAIL )' "$log"; then
    tail -20 "$log" >&2
    exit 1
  fi
  case "$name" in
    original) grep -q '^CPU_CORES ' "$log"; grep -q 'QA checks 2 issues 0' "$log";;
    matched) grep -q '^MERIDIAN_BENCH ' "$log";;
    *) [[ "$(grep -c '^MERIDIAN_BENCH ' "$log")" == 4 ]];;
  esac
  touch "$log.ok"
}

for ((r=1; r<=rounds; r++)); do
  for size in ${SIZES:-1600x940 3840x1600}; do
    if [[ "$integrated" != skip ]]; then
      if [[ ${COMPARE:-1} == 1 ]]; then
        run original "$integrated" "$size"
        run matched "$integrated" "$size" -- --benchmark --preset=3 --seconds=6 --pixels=1327104
      fi
      run economy "$integrated" "$size" -- --benchmark --preset=3 --seconds=6 --clients
      if [[ ${EVENING:-0} == 1 ]]; then
        run evening "$integrated" "$size" -- --blue-hour --benchmark --preset=3 --seconds=6 --clients
      fi
    fi
    if [[ "$fast" != skip ]]; then
      run high "$fast" "$size" -- --benchmark --preset=1 --seconds=6 --clients
    fi
  done
done
python3 tools/results.py "$out"
