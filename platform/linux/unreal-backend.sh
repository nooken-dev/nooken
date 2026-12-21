#!/usr/bin/env bash
# The Windows client uses stdin/stdout as a binary pipe. Keep build and
# startup diagnostics on stderr, including on a first launch from source.
set -euo pipefail
cache="$HOME/.cache/puffin/unreal"
host="$cache/target/release/puffin-wayland"
export PUFFIN_COMPOSITOR_LIBRARY="$cache/compositor/libpuffin_wayland.so"
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
case ${1:-} in
  --build|--qa|'') ;;
  *) echo "Usage: unreal-backend.sh [--build|--qa]" >&2; exit 2 ;;
esac

build_backend() (
  if [[ ${BASH_SOURCE[0]##*/} == backend.sh ]]; then
    cd -P "$cache/source"
  else
    cd -P "$(dirname "${BASH_SOURCE[0]}")/../.."
  fi
  if [[ $PWD == /mnt/[a-z]/* || $cache == /mnt/[a-z]/* ]]; then
    echo 'Build the Wayland host from the Linux filesystem inside PuffinBay.' >&2
    exit 1
  fi
  [[ -f platform/linux/bridge/Cargo.toml && -f platform/linux/compositor/Makefile ]] || {
    echo 'Run bash platform/linux/unreal-backend.sh --build from the Puffin Bay checkout.' >&2
    exit 1
  }
  mkdir -p "$cache"
  exec 9>"$cache/build.lock"
  flock 9
  export CARGO_TARGET_DIR="$cache/target"
  cargo build --manifest-path platform/linux/bridge/Cargo.toml --locked --offline \
    --release --no-default-features --features unreal --lib --bin puffin-wayland
  make --no-print-directory -C platform/linux/compositor OUT="$cache/compositor"
  install -m 755 "$CARGO_TARGET_DIR/release/libgameos_bridge.so" "$cache/libBayServices.so.new"
  mv -f "$cache/libBayServices.so.new" "$cache/libBayServices.so"
  install -m 700 platform/linux/unreal-backend.sh "$cache/backend.sh.new"
  mv -f "$cache/backend.sh.new" "$cache/backend.sh"
)
if [[ ${1:-} == --build || ! -x $host || ! -s $PUFFIN_COMPOSITOR_LIBRARY ]]; then
  build_backend >&2
fi
if [[ ${1:-} == --build ]]; then exit 0; fi

if [[ -f "$cache/source/platform/linux/unreal-refresh.sh" ]]; then
  source "$cache/source/platform/linux/unreal-refresh.sh"
fi
# A private nested display never needs access to the host's display sockets.
unset DISPLAY WAYLAND_DISPLAY WAYLAND_SOCKET XAUTHORITY PUFFIN_SERVE
export GTK_USE_PORTAL=0 NO_CHROME_XDG_PORTAL_FILE_DIALOG=1
if [[ ${1:-} == --qa ]]; then
  umask 077
  qa=$(mktemp -d /tmp/puffin-unreal.XXXXXXXX)
  trap 'rm -rf -- "$qa"' EXIT
  export PUFFIN_WORKSPACE_QA="$qa" PUFFIN_PROJECT="$qa/empty" HOME="$qa/home"
  export XDG_CONFIG_HOME="$qa/config" XDG_DATA_HOME="$qa/data" XDG_CACHE_HOME="$qa/cache"
  export XDG_RUNTIME_DIR="$qa/run" XDG_STATE_HOME="$qa/state" GSETTINGS_BACKEND=keyfile
  unset DBUS_SESSION_BUS_ADDRESS DBUS_STARTER_ADDRESS DBUS_STARTER_BUS_TYPE
  mkdir "$qa"/{home,empty,config,data,cache,run,state}
  cd "$HOME"
  "$host"
else
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$UID}"
  export PUFFIN_PROJECT="${PUFFIN_PROJECT:-$HOME}"
  cd "$HOME"
  exec "$host"
fi
