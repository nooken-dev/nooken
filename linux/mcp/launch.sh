#!/usr/bin/env bash
# Keep the client command stable across game installations.
set -euo pipefail
here=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
exec /usr/bin/python3 -I -B "$here/server.py" "$@"
