#!/usr/bin/env bash
# Regenerate the Unreal island payload entirely on the Linux filesystem.
set -euo pipefail
cd -P "$(dirname "${BASH_SOURCE[0]}")/../.."
[[ -s island/project.godot && -s bridge/catalog.json && "$PWD" != /mnt/[a-z]/* ]] || {
  echo 'Run the asset compiler from a Linux checkout.' >&2; exit 1;
}
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
export XDG_CACHE_HOME="$HOME/.cache/puffin/unreal/bake"
export CARGO_TARGET_DIR="$HOME/.cache/puffin/unreal/target"
export CARGO_NET_OFFLINE=true
cache="$XDG_CACHE_HOME/puffin"
game="$cache/island"
mkdir -p "$cache/bridge" unreal/Content
cp bridge/catalog.json "$cache/bridge/"
bash linux/run.sh --prepare
stage=$(mktemp -d "$cache/bay.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
"${GODOT:-godot}" --headless --disable-crash-handler --path "$game" --script "$PWD/unreal/Tools/Bake.gd" -- "$stage"
for name in Island.json Meshes.bin Coast.bin Interface.png 'Welcome/Welcome to Puffin Bay.mp4'; do
  [[ -s "$stage/$name" ]] || { echo "Missing baked $name" >&2; exit 1; }
done
cp bridge/catalog.json island/art/miniatures*.png "$stage/"
mkdir -p "$stage/audio/art"
cp island/audio/art/*.png "$stage/audio/art/"
rsync -a --include='*/' --include='*.ogg' --exclude='*' island/audio/ "$stage/audio/"
rsync -a -- "$stage/" unreal/Content/Bay/
