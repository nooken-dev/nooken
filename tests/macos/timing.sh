#!/bin/bash
# Compare the same capture under full and partial texture uploads. This
# measures CPU-side handoff. The in-game checks measure drawn frames.
set -euo pipefail
cd "$(dirname "$0")"
stage=$(mktemp -d "${TMPDIR:-/tmp}/nooked-timing.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
xcrun clang -O3 -Wall -fobjc-arc -fblocks -mmacosx-version-min=14.4 \
    -framework Cocoa -framework ScreenCaptureKit -framework ApplicationServices \
    -framework CoreVideo -framework CoreMedia -framework Accelerate -framework QuartzCore \
    ../*.m FrameTiming.m -o "$stage/capture"
for mode in full rows; do
    "$stage/capture" "--$mode" > "$stage/$mode"
    python3 - "$stage/$mode" "$mode" <<'PY'
import statistics
import sys

with open(sys.argv[1], encoding="utf-8") as log:
    samples = [list(map(float, line.split())) for line in log]
if len(samples) != 48:
    raise SystemExit("Incomplete capture")
print(sys.argv[2], "at", int(samples[0][1]), "×", int(samples[0][2]), "after 3 warmup changes")
for index, label in enumerate(("Draw to pixels (ms)", "Age on poll (ms)", "Copy (ms)", "Bytes copied"), 3):
    values = sorted(row[index] for row in samples[3:])
    print(label, "median", statistics.median(values), "p95", values[int(len(values) * .95)])
PY
done
