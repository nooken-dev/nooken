#!/usr/bin/env bash
# Regenerate the Unreal island payload entirely on the Linux filesystem.
set -euo pipefail
cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.."
[[ -s game/project.godot && -s platform/bridge/catalog.json && "$PWD" != /mnt/[a-z]/* ]] || {
  echo 'Run the asset compiler from a Linux checkout.' >&2; exit 1;
}
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
export XDG_CACHE_HOME="$HOME/.cache/puffin/unreal/bake"
export CARGO_TARGET_DIR="$HOME/.cache/puffin/unreal/target"
export CARGO_NET_OFFLINE=true
cache="$XDG_CACHE_HOME/puffin"
game="$cache/island"
mkdir -p experiments/unreal/Content
bash scripts/launch/linux.sh --prepare
stage=$(mktemp -d "$cache/bay.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
"${GODOT:-godot}" --headless --disable-crash-handler --path "$game" \
  --script "$PWD/experiments/unreal/Tools/Bake.gd" -- "$stage" "$PWD/platform/bridge/catalog.json"
for name in Island.json Meshes.bin Coast.bin Interface.png catalog.json 'Welcome/Welcome to Puffin Bay.mp4'; do
  [[ -s "$stage/$name" ]] || { echo "Missing baked $name" >&2; exit 1; }
done
cp game/assets/art/miniatures*.png "$stage/"
mkdir -p "$stage/audio/art"
cp plugins/phone/godot/art/*.png "$stage/audio/art/"
rsync -a --include='*/' --include='*.ogg' --exclude='*' game/audio/ "$stage/audio/"
mkdir -p "$stage/audio/songs"
cp plugins/phone/godot/songs/*.ogg "$stage/audio/songs/"
rsync -a -- "$stage/" experiments/unreal/Content/Bay/
