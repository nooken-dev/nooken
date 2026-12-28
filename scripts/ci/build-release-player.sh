#!/usr/bin/env bash
set -euo pipefail

export CARGO_TARGET_DIR="$RUNNER_TEMP/nooken-cargo"
export NOOKEN_PLAYER_BUILD="$PWD/build"
NOOKEN_BUILD_REVISION=$(git rev-parse HEAD)
export NOOKEN_BUILD_REVISION
export NOOKEN_EXTERNAL_PLUGINS=none

python3 -m unittest tests.linux.test_player_update tests.linux.test_wayland_engine

engine="$HOME/.cache/nooken/wayland-engine/godot-4.8"
source scripts/launch/wayland-engine.sh
if ! nooken_engine_current "$engine" || ! nooken_engine_current "$engine-run"; then
  JOBS="$(nproc)" bash platform/linux/build-godot.sh
fi
nooken_package_engine "$engine" build/engine/godot
nooken_package_engine "$engine-run" build/engine/godot-run
for binary in godot godot-run; do
  python3 -B tests/linux/wayland_shutdown.py --godot "build/engine/$binary" \
    --out "$RUNNER_TEMP/wayland-shutdown-$binary" --runs 10
done

cargo test --locked --manifest-path platform/linux/mcp/Cargo.toml
cargo test --locked --manifest-path platform/window-manager/Cargo.toml
cargo test --locked --manifest-path platform/linux/desktop/outputs/Cargo.toml
make -C platform/linux/compositor prepare
cargo test --locked --manifest-path platform/linux/compositor/Cargo.toml
cargo test --locked --manifest-path platform/linux/compositor/share/Cargo.toml
bash scripts/launch/linux.sh --prepare

qa=$(mktemp -d)
trap 'rm -rf -- "$qa"' EXIT
cat > "$qa/smoke.toml" <<'TOML'
[game.session]
agent_tools_enabled = false
tutorial_enabled = false
TOML

# Exercise the release template through the same launcher used by installed builds.
XDG_CACHE_HOME="$qa/cache" XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" XDG_STATE_HOME="$qa/state" \
  NOOKEN_GAME_CONFIG="$qa/smoke.toml" NOOKEN_PLAYER_PREPARED=1 NOOKEN_QA_REQUIRE_RELEASE=1 \
  timeout 150 bash scripts/launch/linux.sh --update-smoke
