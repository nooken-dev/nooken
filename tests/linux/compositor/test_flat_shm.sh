#!/usr/bin/env bash
# Exercise both sides of a private Wayland socketpair without a desktop or graphics device.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../../platform/linux/compositor"
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NOOKEN_PACING_FEEDBACK NOOKEN_PACING_SAMPLE
ulimit -c 0

toolchain=()
target=()
if [[ $# == 1 && $1 == --sanitize ]]; then
    # AddressSanitizer is a nightly rustc option. An explicit target leaves host build scripts alone.
    toolchain=(+nightly)
    target=(--target "$(rustc +nightly -vV | awk '/^host:/ {print $2}')")
    export RUSTFLAGS="${RUSTFLAGS:-} -Zsanitizer=address -Cforce-frame-pointers=yes"
elif (( $# )); then
    echo "usage: $0 [--sanitize]" >&2
    exit 2
fi

bash prepare-smithay.sh
# Cargo's artifact path includes its compilation hash and follows CARGO_TARGET_DIR.
executable=$(cargo "${toolchain[@]}" test --locked --lib --no-default-features --no-run \
    --message-format=json-render-diagnostics "${target[@]}" | python3 -c '
import json, sys
tests = [event["executable"] for event in map(json.loads, sys.stdin)
         if event.get("executable") and event["target"]["name"] == "puffin_wayland"]
if len(tests) != 1:
    sys.exit("expected one compositor test executable")
print(tests[0])
')

# Binding an engine handle across two statically linked copies of libwayland would mask ABI failures.
imports=$(nm -D --undefined-only "$executable")
for symbol in wl_display_connect_to_fd wl_proxy_create_wrapper; do
    if ! grep -Eq " U $symbol(@|$)" <<<"$imports"; then
        echo "$symbol must come from the shared Wayland client" >&2
        exit 1
    fi
done
timeout 20s "$executable" presenter::

# Drive both presentation feedback outcomes without changing another test's environment.
case_name=presenter::tests::the_private_queue_never_dispatches_the_engine_and_retries_static_cursor_writes
feedback=$(NOOKEN_PACING_FEEDBACK=1 NOOKEN_PACING_SAMPLE=1 timeout 20s "$executable" --exact "$case_name" --nocapture 2>&1)
for record in 'APP_CLOCK 1' 'APP_PRESENT 1000000002 1' 'APP_PRESENT 0 0' 'APP_DAMAGE 787 1406'; do
    if ! grep -Fxq "$record" <<<"$feedback"; then
        printf 'Missing host timing record %s\n%s\n' "$record" "$feedback" >&2
        exit 1
    fi
done
