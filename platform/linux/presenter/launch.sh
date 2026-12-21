#!/usr/bin/env bash
# Sourced by scripts/launch/linux.sh --high-refresh. The game, compiled assets, extension
# builds and profiles stay on ext4. Only the presentation process uses Win32.
build_presenter() {
  [[ -n ${WSL_DISTRO_NAME:-} && -e /dev/dxg ]] || {
    echo "Use --high-refresh from WSL2, or omit it to run native Linux." >&2
    exit 2
  }
  local target=x86_64-pc-windows-gnu
  cargo build --locked --manifest-path platform/linux/presenter/Cargo.toml --target "$target" "${build_flags[@]}"
  install -m 755 "$CARGO_TARGET_DIR/$target/$profile/puffin_presenter.dll" "$game/bin/gameos_bridge.dll"
}

run_presenter() {
  local binary=${PUFFIN_HOST_GODOT:-} local_app temp pack
  if [[ -z $binary ]]; then
    local_app=$(powershell.exe -NonInteractive -NoProfile -Command '[Environment]::GetFolderPath("LocalApplicationData")' </dev/null | tr -d '\r')
    binary="$(wslpath -u "$local_app")/GameOSTools/Godot_v4.8-stable_win64_console.exe"
  fi
  [[ -f $binary ]] || {
    echo "Set PUFFIN_HOST_GODOT to the Windows Godot 4.8 executable's /mnt/... path." >&2
    exit 2
  }

  local flags=() qa session
  qa=${PUFFIN_WAYLAND_QA:-${PUFFIN_WORKSPACE_QA:-}}
  if [[ ${1:-} == --verify-island ]]; then
    qa=$(mktemp -d "$cache/wayland-check.XXXXXX")
    export PUFFIN_WAYLAND_QA="$qa"
    user_args=("$@")
    set --
  fi
  if [[ -n $qa ]]; then
    session="$qa"
    flags+=(--audio-driver Dummy)
  else
    session=$(mktemp -d "$cache/play.XXXXXX")
  fi
  export PUFFIN_SESSION="$session" PUFFIN_BACKEND="$repo/platform/linux/presenter/backend.sh"
  export PUFFIN_LINUX_GODOT
  PUFFIN_LINUX_GODOT=$(realpath "$(command -v "$godot")")
  export PUFFIN_DISTRO="$WSL_DISTRO_NAME" PUFFIN_USER="$(id -un)"
  export PUFFIN_USERDIR="${XDG_DATA_HOME:-$HOME/.local/share}/GameOS/Puffin Bay"
  # Propagate only the public session paths across WSL interop. The two app
  # launchers load their profiles and environment inside the Linux process.
  export WSLENV="PUFFIN_LINUX_GODOT:PUFFIN_SESSION:PUFFIN_BACKEND:PUFFIN_DISTRO:PUFFIN_USER:PUFFIN_USERDIR/p:PUFFIN_GAME_CONFIG_SOURCE/p:PUFFIN_GAME_CONFIG/p:PUFFIN_WAYLAND_QA/p:PUFFIN_WORKSPACE_QA/p:PUFFIN_VERIFY_AGENTS:PUFFIN_WINDOWS_REFERENCE/p:PUFFIN_APP_HZ:PUFFIN_CODEX_EVENTS:PUFFIN_OPENCODE_EVENTS:${WSLENV:-}"
  local win_session
  win_session=$(wslpath -w "$session")
  echo "Puffin Bay host renderer. Linux log directory $session"
  pack="$cache/presenter.pck"
  # A temporary, read-only runtime pack avoids thousands of cross-VM file
  # opens while loading the world. Never copy the checkout, build tree or save.
  if [[ ${PUFFIN_STAGE_PACK:-1} == 1 ]]; then
    temp=$(wslpath -u "$(powershell.exe -NonInteractive -NoProfile -Command '[IO.Path]::GetTempPath()' </dev/null | tr -d '\r')")
    PUFFIN_TEMP_PACK=$(mktemp --suffix=.pck "$temp/PuffinRenderer-XXXXXXXX")
    trap 'unlink -- "$PUFFIN_TEMP_PACK"' EXIT
    cp -- "$pack" "$PUFFIN_TEMP_PACK"
    pack="$PUFFIN_TEMP_PACK"
  fi
  "$binary" --main-pack "$(wslpath -w "$pack")" --rendering-method forward_plus --rendering-driver d3d12 \
    --gpu-index "${PUFFIN_GPU:-0}" --log-file "$win_session/renderer.log" "${opts[@]}" "${flags[@]}" "$@" -- "${user_args[@]}"
}
