#!/usr/bin/env bash
# One isolated Wayland client/server pair, no compositor or graphics device needed.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
compositor=../../../platform/linux/compositor
if ! pkg-config --atleast-version=0.20.3 wlroots-0.20; then
    exec bash "$compositor/with-wlroots.sh" bash ./test_flat_shm.sh "$@"
fi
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
packages=(wlroots-0.20 wayland-server wayland-client pixman-1 libdrm)
# Resolve the private server's protocol interfaces first. Godot owns the
# display and surface, so their client calls must use its shared Wayland ABI.
libs=$(pkg-config --libs "${packages[@]}")
"${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Wpedantic -Wno-unused-parameter \
    -DWLR_USE_UNSTABLE -I"$build" -I"$compositor" $(pkg-config --cflags "${packages[@]}") \
    "${flags[@]}" -pthread -Wl,--wrap=wl_display_flush -Wl,--exclude-libs,ALL -Wl,--gc-sections \
    test_flat_shm.c "$compositor/flat_shm.c" "$build/presentation-time.c" \
    ${libs//-lwayland-client/} -l:libwayland-client.so.0 -o "$build/test_flat_shm"

# Linking both ends of this test to a private client would mask a crash
# when passing handles between different libwayland-client versions.
imports=$(nm -D --undefined-only "$build/test_flat_shm")
for symbol in wl_display_connect_to_fd wl_proxy_create_wrapper; do
    if ! grep -Eq " U $symbol(@|$)" <<<"$imports"; then
        echo "$symbol must come from the shared Wayland client" >&2
        exit 1
    fi
done
timeout 10s "$build/test_flat_shm"
