#!/bin/bash
# The macOS Chrome launch path uses a disposable profile for this test.
set -euo pipefail
app=${1:-"$HOME/Applications/Puffin Bay Preview.app"}
codesign --verify --deep --strict "$app"
if pgrep -x 'Puffin Bay Preview' >/dev/null; then echo "Quit the preview before testing."; exit 1; fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/puffin-hover.XXXXXXXX")
stage=$(cd "$stage" && pwd -P)
open -n -W --stderr "$stage/diagnostic.log" "$app" --args --windowed --resolution 1600x960 \
    --log-file "$stage/game.log" -- --verify-mac-window --youtube-hover
cat "$stage/game.log"
# Only remove the throwaway profile named by this launch, after exit.
python3 - "$stage/diagnostic.log" <<'PY'
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

root = Path(subprocess.check_output(["getconf", "DARWIN_USER_TEMP_DIR"], text=True).strip()).resolve()
for line in Path(sys.argv[1]).read_text(errors="replace").splitlines():
    if "Chrome test directory " not in line:
        continue
    path = Path(line.split("Chrome test directory ", 1)[1])
    if (not path.is_dir() or path.is_symlink() or path.resolve().parent != root
            or not re.fullmatch(r"puffin-chrome-check-[0-9A-Fa-f-]{36}", path.name)):
        continue
    for _ in range(30):
        if str(path) not in subprocess.check_output(["ps", "-ax", "-o", "command="], text=True):
            shutil.rmtree(path)
            break
        time.sleep(.1)
PY
grep -Fq 'Mac check 13  []' "$stage/game.log"
