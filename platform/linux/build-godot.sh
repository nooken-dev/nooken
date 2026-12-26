#!/usr/bin/env bash
# Godot 4.8 Wayland companion windows, render-worker shutdown and Cinematic bokeh fixes.
# Keep the system Godot and the renderer of any open game untouched.
set -euo pipefail
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || {
  echo "This build recipe targets Linux x86-64." >&2; exit 2
}
patch_file="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/godot-4.8-wayland-exit.patch"
root="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/wayland-engine"
mkdir -p "$root"
cd "$root"
exec 8>build.lock
flock -n 8 || { echo "The private engine is already building." >&2; exit 1; }

# Pin the exact upstream source and the patched files.
revision=6b1d9928daae3867beddb1110a99468b4b09cf34
thread=platform/linuxbsd/wayland/wayland_thread.cpp
thread_header=platform/linuxbsd/wayland/wayland_thread.h
display=platform/linuxbsd/wayland/display_server_wayland.cpp
wayland_build=platform/linuxbsd/wayland/SCsub
layer_protocol=platform/linuxbsd/wayland/wlr-layer-shell-unstable-v1.xml
bokeh=servers/rendering/renderer_rd/shaders/effects/bokeh_dof.glsl
render_server=servers/rendering/rendering_server_default.cpp
if [[ ! -d source ]]; then
  git clone --single-branch --depth 1 --branch 4.8-stable https://github.com/godotengine/godot.git source
fi
cd source
if [[ "$(git rev-parse HEAD)" != "$revision" ]] || ! git diff --quiet HEAD -- . ":(exclude)$thread" ":(exclude)$thread_header" ":(exclude)$display" ":(exclude)$wayland_build" ":(exclude)$bokeh" ":(exclude)$render_server"; then
  echo "Unexpected engine sources in $PWD. Use a clean cache." >&2
  exit 1
fi
if git diff --quiet HEAD -- "$thread"; then
  git apply --unidiff-zero "$patch_file"
fi
# Also recognize an existing cache containing the earlier exit patch alone.
if [[ $(sha256sum "$thread" | cut -d' ' -f1) == e72f9e2490acae03eeaf8e82ce85b5a8dcc0ef15a48990e50659e7a073bdb539 ]]; then
  git apply --unidiff-zero "${patch_file%/*}/godot-4.8-wayland-cursor.patch"
fi
if [[ $(sha256sum "$thread" | cut -d' ' -f1) == 78fb6cf3779899884dfe05033686407e87fb6033e85c2805d2922503df8bdcf1 ]]; then
  git apply --unidiff-zero "${patch_file%/*}/godot-4.8-wayland-fullscreen.patch"
fi
if [[ $(sha256sum "$thread" | cut -d' ' -f1) == 9e87d03f5a6a93067517519132144e5b76c0b11e3077a0ff3a226f7e1857dc88 ]]; then
  git apply --unidiff-zero "${patch_file%/*}/godot-4.8-wayland-startup.patch"
fi
if git diff --quiet HEAD -- "$display"; then
  git apply --unidiff-zero "${patch_file%/*}/godot-4.8-wayland-intel.patch"
fi
display_hash=$(sha256sum "$display" | cut -d' ' -f1)
case "$display_hash" in
  e20ee2a6c1fe242e8d87b967fc4b20b78abb39ac20df33bf53ffc9af71888759|0e140ed3d29586c76a382c55676d5da862df1e7b47769f608595cb5525f2bf9c)
    # Reuse the exact previous patch set in an existing source cache.
    previous_brand=puffin
    sed -i -e "s/${previous_brand^^}_WSLG/NOOKEN_WSLG/g" \
      -e "s/${previous_brand^^}_WAYLAND_NATIVE_FIFO/NOOKEN_WAYLAND_NATIVE_FIFO/g" "$display"
    display_hash=$(sha256sum "$display" | cut -d' ' -f1)
    ;;
esac
if [[ $display_hash == 01d5312aea06649db4ffdba4d88ec7f2bcbeb56df6b40bf25325d8b3bef2439d ]]; then
  git apply --unidiff-zero "${patch_file%/*}/godot-4.8-high-refresh.patch"
fi
if git diff --quiet HEAD -- "$render_server"; then
  git apply --unidiff-zero "${patch_file%/*}/godot-4.8-render-thread.patch"
fi
if [[ $(sha256sum "$thread" | cut -d' ' -f1) == cafb558f2896c5de8725b6cbefa9e177180f585030819eac9a341e615a17faa4 ]]; then
  git apply "${patch_file%/*}/godot-4.8-wayland-displays.patch"
fi
if [[ $(sha256sum "$thread" | cut -d' ' -f1) == 715aa32543900ba0c135eaf946561c6e0127560228feb1d3faaafab57b6ecdc7 ]]; then
  git apply "${patch_file%/*}/godot-4.8-wayland-companions.patch"
fi
sha256sum -c - <<CHECKS
3f205580ffed8cf79a2ae6532041c5e8be0e62326919d7f40ce72340c88b8acd  $thread
c3639bb43c42b6c23483b924de5b20952bd51f17dcaf90bea535aded7bdb81ca  $thread_header
3adbfcf708793fd8d26054026c54d6ed55032959eff9f82305f38db05018fa68  $display
94192b5b6bb053f1ac7c2952a30f893e3ac97ca8c6902e4aabdb6c7c500a52d4  $wayland_build
ff55841751f18319b4352d6bd783a1fefc246ea01bd33ce798f0b88799fc37e5  $layer_protocol
26fecc84a93a3257aedea9ebb2bd2e0ea563eb9e30c58ed608cd3484eb22403a  $bokeh
65da579af7a8e1314c2f63f4c2abd85effa948e62f38ba1be17e4c491c5b07bb  $render_server
CHECKS

# Retain screen reader support. The installer is part of the pinned source.
if [[ ! -e bin/build_deps/accesskit/version ]]; then
  env -u LOCALAPPDATA python3 -B misc/scripts/install_accesskit.py
fi
(cd bin/build_deps/accesskit && sha256sum -c - <<'CHECKS'
1a99c7a8dac2f5b4fa99ab323d0274ab5a3bbac8bee02220ef941cde4d36af4f  include/accesskit.h
0be31ad70e2dfe97a2711a9f74f26c6fb3aeec1857cbcfe929bc1aa028891018  lib/linux/x86_64/static/libaccesskit.a
CHECKS
)

nice -n 7 "${SCONS:-scons}" platform=linuxbsd target=editor dev_build=no optimize=speed \
  debug_symbols=no lto=none use_sowrap=yes wayland=yes -j"${JOBS:-4}"
engine=bin/godot.linuxbsd.editor.x86_64
version="$("$engine" --version)"
[[ $version == 4.8.stable.*.6b1d9928d ]] || { echo "Unexpected version $version" >&2; exit 1; }
# A newer build only takes effect at the next launch.
install -m 755 "$engine" "$root/godot-4.8.new"
mv -fT -- "$root/godot-4.8.new" "$root/godot-4.8"
touch "$root/godot-4.8.cursor-fd-fixed"
touch "$root/godot-4.8.wayland-displays"
touch "$root/godot-4.8.wayland-companions"
touch "$root/godot-4.8.nooken-env"
echo "Ready for the next Nooken launch at $root/godot-4.8"
