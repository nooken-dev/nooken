#!/usr/bin/env bash
set -euo pipefail

sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  build-essential pkg-config patch curl dbus-daemon \
  libffi-dev libexpat1-dev libwayland-dev libwayland-bin wayland-protocols wayland-utils \
  libdrm-dev libpixman-1-dev libxkbcommon-dev xkb-data xwayland libegl-dev libgles-dev \
  libgbm-dev libclang-dev libspa-0.2-dev libpipewire-0.3-dev pipewire python3-gi gir1.2-gtk-3.0 \
  fonts-dejavu-core sway swaybg
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal --component clippy,rustfmt

cargo run --locked --manifest-path scripts/rust-checks/Cargo.toml -- --check
python3 -m unittest tests.linux.test_window_benchmark tests.linux.test_wayland_engine

make -C platform/linux/compositor prepare
for crate in scripts/rust-checks platform/window-manager platform/linux/desktop/outputs platform/linux/compositor platform/linux/compositor/share; do
  (
    cd "$crate"
    cargo fmt --all -- --check
    cargo clippy --locked --all-targets --all-features -- \
      -D warnings -D clippy::pedantic -D missing_docs -D clippy::missing_docs_in_private_items
    cargo test --locked --all-features
  )
done
cargo test --locked --no-default-features --manifest-path platform/linux/compositor/Cargo.toml

cargo build --locked --manifest-path platform/linux/desktop/outputs/Cargo.toml
/usr/bin/python3 -I tests/linux/test_sway_outputs.py platform/linux/desktop/outputs/target/debug/nooken-outputs

dbus-run-session -- make -C platform/linux/compositor check WINDOW_TEST_ARGS=--x11 CLIPBOARD_TEST_ARGS=--x11
dbus-run-session -- /usr/bin/python3 tests/linux/compositor/test_wayland.py
dbus-run-session -- /usr/bin/python3 tests/linux/compositor/test_xwayland.py
NOOKEN_COMPOSITOR_LIBRARY="$PWD/platform/linux/compositor/build/libnooken_wayland.so" \
  dbus-run-session -- cargo test --locked --no-default-features \
    --manifest-path platform/linux/bridge/Cargo.toml desktop::tests:: -- --ignored --test-threads=1
