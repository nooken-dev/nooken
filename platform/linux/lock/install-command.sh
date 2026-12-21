#!/usr/bin/env bash
set -euo pipefail

# Keep the compositor's command available when the game exits or rolls back.
# Rename an executable instead of overwriting the inode of an active locker.
dest="$HOME/.local/bin/puffin-lock"
mkdir -p -- "$(dirname -- "$dest")"
if cmp -s -- "$1" "$dest" && [[ -x $dest ]]; then exit 0; fi
temporary="$(mktemp -- "$dest.XXXXXX")"
trap 'rm -f -- "$temporary"' EXIT
install -m 755 -- "$1" "$temporary"
mv -fT -- "$temporary" "$dest"
