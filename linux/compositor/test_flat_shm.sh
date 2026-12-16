#!/usr/bin/env bash
# One isolated Wayland client/server pair, no compositor or graphics device needed.
set -euo pipefail
cd "$(dirname "$0")"
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY PUFFIN_PACING_FEEDBACK PUFFIN_PACING_SAMPLE
ulimit -c 0
build=$(mktemp -d)
trap 'rm -rf -- "$build"' EXIT

flags=()
if [[ "$*" == "--sanitize" ]]; then
    flags+=(-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -no-pie)
elif (( $# )); then
    echo "usage: $0 [--sanitize]" >&2
    exit 2
fi

protocol=$(pkg-config --variable=pkgdatadir wayland-protocols)/stable/presentation-time/presentation-time.xml
wayland-scanner client-header "$protocol" "$build/presentation-time.h"
wayland-scanner private-code "$protocol" "$build/presentation-time.c"
packages=(wlroots wayland-client wayland-server pixman-1 libdrm)
"${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Wpedantic -Wno-unused-parameter \
    -DWLR_USE_UNSTABLE -I"$build" $(pkg-config --cflags "${packages[@]}") \
    "${flags[@]}" -pthread -Wl,--wrap=wl_display_flush \
    test_flat_shm.c flat_shm.c "$build/presentation-time.c" \
    $(pkg-config --libs "${packages[@]}") -o "$build/test_flat_shm"
timeout 10s "$build/test_flat_shm"
