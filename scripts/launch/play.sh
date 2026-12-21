#!/usr/bin/env bash
# Start the installed player. The first launch builds the committed checkout.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
export PUFFIN_LAUNCH_SOURCE="$(cd -- "$here/../.." && pwd)"
current="${PUFFIN_PLAYER_HOME:-$HOME/.local/opt/puffin-bay/player}/current"
for installed in "$current/scripts/launch/player.py" "$current/linux/player.py"; do
  if [[ -f $installed ]]; then exec /usr/bin/python3 -I "$installed" launch "$@"; fi
done
exec /usr/bin/python3 -I "$here/player.py" launch "$@"
