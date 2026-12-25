#!/usr/bin/env bash
# Start the installed player. The first launch builds the committed checkout.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
export PUFFIN_LAUNCH_SOURCE="$(cd -- "$here/../.." && pwd)"
current="${PUFFIN_PLAYER_HOME:-$HOME/.local/opt/puffin-bay/player}/current"
installed="$current/scripts/launch/player.py"
if [[ -f $installed ]]; then exec /usr/bin/python3 -I "$installed" launch "$@"; fi
exec /usr/bin/python3 -I "$here/player.py" launch "$@"
