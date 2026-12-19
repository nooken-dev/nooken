#!/usr/bin/env bash
# Player entry point. Use the committed game, even while a build is being edited.
set -euo pipefail
umask 077
cd "$(dirname "${BASH_SOURCE[0]}")/.."
repo=$PWD
cache="${XDG_CACHE_HOME:-$HOME/.cache}/puffin"
mkdir -p "$cache"
exec 8>"$cache/player.lock"
flock -n 8 || { echo "Puffin Bay is already open." >&2; exit 1; }
exec 9>"$cache/session.lock"
flock -n 9 || { echo "Puffin Bay is already running or building." >&2; exit 1; }
if git rev-parse --verify 'HEAD^{commit}' >/dev/null 2>&1; then
  revision=$(git rev-parse --verify 'HEAD^{commit}')
  release="$cache/player"
  # Keep one snapshot. Only replace the private build cache, never user data.
  if [[ ! -f "$release/.revision" || $(<"$release/.revision") != "$revision" ]]; then
    if [[ -e "$release" && ( -L "$release" || ! -f "$release/.revision" ) ]]; then
      echo "Unexpected player cache at $release" >&2
      exit 1
    fi
    work=$(mktemp -d "$cache/player-build.XXXXXXXX")
    # Publish a complete tree, with rollback if the final rename fails.
    trap 'if [[ -d "$work/previous" && ! -e "$release" ]]; then mv -T -- "$work/previous" "$release" || exit 1; fi; rm -rf -- "$work"' EXIT
    mkdir "$work/new"
    git archive "$revision" island bridge linux | tar -xf - -C "$work/new"
    test -s "$work/new/island/project.godot" && test -s "$work/new/linux/run.sh" || exit 1
    # Archived timestamps can move backwards when checking out a prior
    # version. Invalidate native outputs and imports once per snapshot.
    touch "$work/new/bridge/src/lib.rs" "$work/new/linux/compositor/compositor.c"
    export PUFFIN_IMPORT=1
    printf '%s\n' "$revision" > "$work/new/.revision"
    if [[ -d "$release" ]]; then mv -T -- "$release" "$work/previous"; fi
    mv -T -- "$work/new" "$release"
    rm -rf -- "$work"
    trap - EXIT
  fi
  echo "Puffin Bay ${revision:0:7}"
  cd "$release"
  # Archive mtimes can predate unfinished developer builds.
  export PUFFIN_SOURCE_PROJECT="$repo" CARGO_TARGET_DIR="$cache/player-target"
  export PUFFIN_GAME_CONFIG_SOURCE="$repo/island/game.toml"
  export PUFFIN_COMPOSITOR_BUILD="$cache/player-compositor"
fi
# linux/run.sh acquires the same session lock, including when run by developers.
exec 9>&-
/bin/bash linux/run.sh --mcp "$@" 8>&-
