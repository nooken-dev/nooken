#!/usr/bin/env bash
# Start the installed player. The first launch builds the committed checkout.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec /usr/bin/python3 -I "$here/player.py" launch "$@"
