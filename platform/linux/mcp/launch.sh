#!/usr/bin/env bash
# Keep the client command stable across game installations.
set -euo pipefail
here=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
repo=$(cd -- "$here/../../.." && pwd)
if [[ -f "$repo/.revision" ]]; then
  adapter="$repo/build/island/bin/puffin-bay-mcp"
else
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/puffin"
  adapter="${PUFFIN_MCP_BINARY:-${PUFFIN_PLAYER_BUILD:-$cache}/island/bin/puffin-bay-mcp}"
fi
if [[ ! -x "$adapter" ]]; then
  echo "The Puffin Bay MCP executable is missing. Run bash scripts/launch/linux.sh --prepare in the checkout or update the Linux player." >&2
  exit 1
fi
export PUFFIN_MCP_RESOURCES="$here"
exec "$adapter" "$@"
