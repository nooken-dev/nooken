#!/usr/bin/env bash
# Managed releases keep these entry points for older installations and agent links.
set -euo pipefail
release=$1
mkdir -p "$release/linux/mcp/skills/puffin-bay"
cat > "$release/linux/run.sh" <<'SH'
#!/usr/bin/env bash
exec /bin/bash "$(dirname -- "$0")/../scripts/launch/linux.sh" "$@"
SH
cat > "$release/linux/player.py" <<'PY'
import os
import sys
from pathlib import Path

player = Path(__file__).resolve().parent.parent / "scripts/launch/player.py"
os.execv(sys.executable, [sys.executable, "-I", str(player), *sys.argv[1:]])
PY
cat > "$release/linux/mcp/launch.sh" <<'SH'
#!/usr/bin/env bash
here=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
exec /bin/bash "$here/../../platform/linux/mcp/launch.sh" "$@"
SH
chmod +x "$release/linux/run.sh" "$release/linux/mcp/launch.sh"
cp "$release/platform/linux/mcp/skills/puffin-bay/SKILL.md" "$release/linux/mcp/skills/puffin-bay/"
