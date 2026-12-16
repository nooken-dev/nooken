#!/usr/bin/env bash
# Godot 4.8 Wayland fixes for shutdown and custom cursor descriptor lifetime.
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

# Pin the exact upstream source and the single changed source file.
revision=6b1d9928daae3867beddb1110a99468b4b09cf34
thread=platform/linuxbsd/wayland/wayland_thread.cpp
if [[ ! -d source ]]; then
  git clone --single-branch --depth 1 --branch 4.8-stable https://github.com/godotengine/godot.git source
fi
cd source
if [[ "$(git rev-parse HEAD)" != "$revision" ]] || ! git diff --quiet HEAD -- . ":(exclude)$thread"; then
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
echo "78fb6cf3779899884dfe05033686407e87fb6033e85c2805d2922503df8bdcf1  $thread" | sha256sum -c -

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
echo "Ready for the next Puffin Bay launch at $root/godot-4.8"
