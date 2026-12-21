#!/usr/bin/env bash
# Keep Unreal's Vulkan 1.1 driver separate from both system Mesa and Godot.
set -euo pipefail
cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.."
export PUFFIN_DZN_UNREAL=1
export XDG_CACHE_HOME="$HOME/.cache/puffin/unreal/driver"
stock="$HOME/.cache/puffin/dzn"
dest="$XDG_CACHE_HOME/puffin/dzn"
mkdir -p "$dest"
for file in mesa-26.3.2.tar.xz directx-1.619.1.tar.gz wayland-protocols-1.49.tar.xz; do
  if [[ -s "$stock/$file" && ! -e "$dest/$file" ]]; then cp "$stock/$file" "$dest/"; fi
done
if [[ -d "$stock/wheelhouse" ]]; then export PIP_FIND_LINKS="$stock/wheelhouse"; fi
bash platform/linux/build-dzn.sh
