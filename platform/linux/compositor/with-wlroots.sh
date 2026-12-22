#!/usr/bin/env bash
# Select a compatible system wlroots or build the headless stack privately.
# Only the build command sees these paths. Godot and its child
# applications keep the host's normal Wayland client, GPU and audio drivers.
set -euo pipefail
if (( !$# )); then
    echo "usage: bash $0 make -C platform/linux/compositor [make options]" >&2
    exit 2
fi
if pkg-config --atleast-version=0.20.3 wlroots-0.20; then
    exec "$@"
fi

x11=disabled
if pkg-config --exists xwayland xau xcb xcb-composite xcb-ewmh xcb-icccm xcb-render xcb-res 'xcb-xfixes >= 1.15'; then
    x11=enabled
fi
# GPU buffers (linux-dmabuf) need Mesa's EGL, GLES and GBM headers. On
# Ubuntu: libegl-dev libgles-dev libgbm-dev. Without them displays use Pixman only.
gpu=pixman
renderers='[]'
allocators='[]'
if pkg-config --exists egl glesv2 'gbm >= 21.1'; then
    gpu=gles2
    renderers=gles2
    allocators=gbm
fi
# Changing a pin or a build flag invalidates the cached SDK. Do not replace
# the system packages used by Sway, WSLg or other desktop applications.
key=$(sha256sum "${BASH_SOURCE[0]}" | cut -c1-12)
prefix="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/wlroots-0.20.3-$x11-$gpu-$key"
export PATH="$prefix/bin:$PATH"
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig:$prefix/share/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"

build() {
    local name=$1 url=$2 tag=$3 commit=$4
    shift 4
    local src="$work/$name"
    echo "Building $name $tag"
    git init -q "$src"
    git -C "$src" fetch --quiet --depth=1 "$url" "refs/tags/$tag"
    if [[ $(git -C "$src" rev-parse 'FETCH_HEAD^{commit}') != "$commit" ]]; then
        echo "Unexpected commit for $name $tag" >&2
        exit 1
    fi
    git -C "$src" checkout -q --detach "$commit"
    meson setup "$src/build" "$src" --prefix="$prefix" --libdir=lib \
        --default-library=static --buildtype=release --wrap-mode=nofallback -Db_staticpic=true "$@"
    meson compile -C "$src/build"
    meson install -C "$src/build" --no-rebuild
}

bootstrap() (
    umask 077
    mkdir -p "$prefix"
    exec 7>"$prefix/build.lock"
    flock 7
    if [[ -e "$prefix/ready" ]]; then exit 0; fi
    work=$(mktemp -d "$prefix/build.XXXXXXXX")
    trap 'rm -rf -- "$work"' EXIT
    local upstream=https://gitlab.freedesktop.org
    build wayland "$upstream/wayland/wayland.git" 1.26.0 87cc8a8728a923fc57938faa81ba0e74f34ecdc7 \
        -Ddocumentation=false -Dtests=false -Ddtd_validation=false
    build wayland-protocols "$upstream/wayland/wayland-protocols.git" 1.50 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8 \
        -Dtests=false
    build libdrm "$upstream/mesa/drm.git" libdrm-2.4.134 e984d448b8b17aab853369e6c203e53719f46de1 \
        -Dauto_features=disabled -Dtests=false
    build pixman "$upstream/pixman/pixman.git" pixman-0.46.4 9cc163c9da0fb4da430641715313d95a6ec466d9 \
        -Dtests=disabled -Ddemos=disabled -Dopenmp=disabled
    build xkbcommon https://github.com/xkbcommon/libxkbcommon.git xkbcommon-1.9.2 dd642359f8d43c09968e34ca7f1eb1121b2dfd70 \
        -Denable-tools=false -Denable-x11=false -Denable-docs=false -Denable-wayland=false \
        -Denable-xkbregistry=false -Dxkb-config-root=/usr/share/X11/xkb -Dx-locale-root=/usr/share/X11/locale
    # Section GC drops wlroots' unused Wayland client backend. It would
    # otherwise require newer client functions than Ubuntu 24.04 provides.
    build wlroots "$upstream/wlroots/wlroots.git" 0.20.3 4748d7d6088bf598e8f0858f128b9d2c99f3f6e0 \
        '-Dc_args=-ffunction-sections -fdata-sections' -Dexamples=false -Dbackends=[] -Drenderers="$renderers" \
        -Dallocators="$allocators" -Dsession=disabled -Dcolor-management=disabled -Dxwayland="$x11" -Dxcb-errors=disabled
    pkg-config --exact-version=0.20.3 wlroots-0.20
    touch "$prefix/ready"
)

if [[ ! -e "$prefix/ready" ]]; then
    echo "Preparing the private wlroots 0.20.3 build in $prefix" >&2
    mkdir -p "$prefix"
    trap 'tail -30 "$prefix/build.log" >&2' ERR
    bootstrap >"$prefix/build.log" 2>&1
    trap - ERR
fi
if ! pkg-config --exact-version=0.20.3 wlroots-0.20; then
    echo "The cached wlroots build at $prefix is incomplete. Check $prefix/build.log." >&2
    exit 1
fi
exec "$@"
