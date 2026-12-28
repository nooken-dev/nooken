#!/usr/bin/env bash
set -euo pipefail

sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  build-essential pkg-config patch curl scons python3-zstandard \
  libffi-dev libexpat1-dev libwayland-dev libwayland-bin wayland-protocols libdrm-dev libpixman-1-dev \
  libxkbcommon-dev xkb-data xwayland libegl-dev libgles-dev libgbm-dev libclang-dev \
  libspa-0.2-dev libpipewire-0.3-dev libpam0g-dev libvulkan1 mesa-vulkan-drivers libpulse0 rsync sway wtype
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal
