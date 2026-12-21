#!/usr/bin/env bash
# A separate, disposable Godot project using Puffin Bay's native Wayland bridge.
set -euo pipefail
umask 077
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../.." && pwd)
cd "$repo"
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
cache="${MERIDIAN_CACHE:-$HOME/.cache/meridian-preview}"
user="${MERIDIAN_DATA:-$HOME/.local/share/meridian-preview}"
unset MERIDIAN_QA
if [[ "${1:-}" == --qa ]]; then user="$cache/qa/profile"; fi
tools="${PUFFIN_ENGINE_CACHE:-$HOME/.cache/puffin}"
godot="${GODOT:-$tools/wayland-engine/godot-4.8}"
if [[ ! -x "$godot" ]]; then godot=$(command -v godot || :); fi
[[ -x "$godot" ]] || { echo "Install Godot 4.8 or set GODOT to its full path." >&2; exit 1; }
[[ "$cache" = /* && "$user" = /* && "$cache" != "$tools" && "$user" != "$HOME" ]] || exit 1
mkdir -p "$cache" "$user"/{config,data,state,work}
exec 8>"$cache/session.lock"
flock -n 8 || { echo 'Meridian is already running or building.' >&2; exit 1; }
game="$cache/runtime"
if [[ ! -e "$game" ]]; then mkdir "$game"; touch "$game/.meridian-runtime"; fi
[[ -f "$game/.meridian-runtime" && ! -L "$game" && -s "$here/game/project.godot" ]] || { echo "Unexpected cache directory" >&2; exit 2; }
# Keep editor-generated metadata if a new source asset has no sidecar yet.
# Checked-in import settings still override the cached versions.
rsync -rtc --delete --exclude=/.meridian-runtime --exclude=/.godot/ --exclude=/bin/ --exclude=/desktop/ \
  --filter='protect *.import' --filter='protect *.uid' "$here/game/" "$game/"
mkdir -p "$game"/{bin,desktop}
cp -p game/desktop/{app_cursor,window_texture}.gd{,.uid} "$game/desktop/"
cp -p game/gameos.gdextension{,.uid} "$game/"
export CARGO_TARGET_DIR="${MERIDIAN_BUILD:-$HOME/.cache/meridian-preview/build}/target"
export PUFFIN_COMPOSITOR_LIBRARY="$(dirname "$CARGO_TARGET_DIR")/wayland/libpuffin_wayland.so"
cargo build --release --locked --manifest-path platform/linux/bridge/Cargo.toml
make --no-print-directory -C platform/linux/compositor OUT="$(dirname "$PUFFIN_COMPOSITOR_LIBRARY")"
install -m755 "$CARGO_TARGET_DIR/release/libgameos_bridge.so" "$game/bin/"
export XDG_DATA_DIRS="${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
export XDG_CONFIG_HOME="$user/config" XDG_DATA_HOME="$user/data" XDG_STATE_HOME="$user/state" XDG_CACHE_HOME="$cache/xdg"
export PUFFIN_CODEX_EVENTS=0 PUFFIN_OPENCODE_EVENTS=0 PUFFIN_PROJECT="$user/work"
unset PUFFIN_SERVE PUFFIN_WORKSPACE_QA PUFFIN_WAYLAND_QA PUFFIN_CURSOR_FD_FIXED PUFFIN_DOZEN PUFFIN_WSLG PUFFIN_DIRECT_WAYLAND
if [[ -e "$godot.cursor-fd-fixed" ]]; then export PUFFIN_CURSOR_FD_FIXED=1; fi
dzn="$tools/dzn/local/share/vulkan/icd.d/dzn_icd.x86_64.json"
if [[ -e /dev/dxg && -s "$dzn" ]]; then
  export VK_DRIVER_FILES="$dzn" PUFFIN_DOZEN=1 PUFFIN_WSLG=1 PUFFIN_DZN_FAST_PRESENT=1
  export MESA_D3D12_DEFAULT_ADAPTER_NAME="${MESA_D3D12_DEFAULT_ADAPTER_NAME:-NVIDIA}"
fi
if [[ "${1:-}" == --qa ]]; then
  shift
  export MERIDIAN_QA=1 PUFFIN_WORKSPACE_QA="$cache/qa"
  mkdir -p "$PUFFIN_WORKSPACE_QA"/{firefox,bin,config,data,home,empty,cache}
  export PUFFIN_FIREFOX_PROFILE="$PUFFIN_WORKSPACE_QA/firefox"
  cp "$here/game/field/alpine.png" "$PUFFIN_WORKSPACE_QA/"
  cp "$here/tools/fixture.html" "$PUFFIN_WORKSPACE_QA/page.html"
  echo 'user_pref("browser.shell.checkDefaultBrowser", false);' >"$PUFFIN_FIREFOX_PROFILE/user.js"
  echo "user_pref(\"browser.startup.homepage\",\"file://$PUFFIN_WORKSPACE_QA/page.html\");" >>"$PUFFIN_FIREFOX_PROFILE/user.js"
fi
args=(--path "$game" --rendering-driver vulkan --rendering-method "${MERIDIAN_RENDERER:-mobile}")
manifest="$(cd "$here/game" && find . -type f ! -path './.godot/*' ! -path './bin/*' ! -path './desktop/*' -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum)"
if [[ ! -s "$game/.godot/extension_list.cfg" || ! -d "$game/.godot/imported" || "$manifest" != "$(cat "$cache/imported" 2>/dev/null || :)" || "${MERIDIAN_IMPORT:-0}" == 1 ]]; then
  for pass in 1 2; do
    status=0
    "$godot" --path "$game" --headless --import 8>&- >"$cache/import.log" 2>&1 || status=$?
    if [[ "$status" == 0 ]]; then break; fi
    # The 4.8 editor can abort while tearing down a first cold import.
    # Retry the import only. A launched player or a script error is never retried.
    if [[ "$status" != 134 || "$pass" == 2 ]] || grep -Eq '^(SCRIPT ERROR|SHADER ERROR|ERROR):' "$cache/import.log"; then
      tail -48 "$cache/import.log" >&2
      exit "$status"
    fi
    cp "$cache/import.log" "$cache/import-first.log"
  done
  if grep -Eq '^(SCRIPT ERROR|SHADER ERROR|ERROR):' "$cache/import.log"; then tail -54 "$cache/import.log";exit 1;fi
  echo "$manifest" >"$cache/imported"
fi
[[ "${1:-}" == --prepare ]] && exit 0
[[ -n "${WAYLAND_DISPLAY:-}" && -n "${XDG_RUNTIME_DIR:-}" ]] || { echo "A Wayland desktop is required"; exit 2; }
# Parse the exit with the launch. A source update while playing cannot
# cause Bash to resume part way through the updated launcher on shutdown.
{
  "$godot" "${args[@]}" --display-driver wayland "$@" 8>&-
  exit 0
}
