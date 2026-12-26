#!/usr/bin/env bash
# Source from linux.sh and the Linux release job. Capability markers belong
# to the exact executable that was built, including when a launcher links it.

landside_engine_has() {
  local binary=$1 marker="$1.$2"
  [[ -x $binary && -f $marker && ! $binary -nt $marker ]]
}

landside_package_engine() {
  local source=$1 target=$2 capability
  local capabilities=(cursor-fd-fixed wayland-displays wayland-companions wayland-focus wayland-retarget)
  for capability in "${capabilities[@]}"; do
    if ! landside_engine_has "$source" "$capability"; then
      echo "Missing or outdated Godot capability: $capability" >&2
      return 1
    fi
  done
  install -Dm755 -p -- "$source" "$target" || return 1
  for capability in "${capabilities[@]}"; do
    install -m644 -p -- "$source.$capability" "$target.$capability" || return 1
  done
}

landside_direct_moves() {
  landside_engine_has "$1" wayland-displays && landside_engine_has "$1" wayland-retarget
}

# An explicit executable always wins. Otherwise prefer a patched private
# build, unless only the bundled build supports direct fullscreen moves.
landside_choose_engine() {
  local cached=$1 packaged=$2
  if [[ -n ${GODOT:-} ]]; then
    printf '%s\n' "$GODOT"
  elif [[ -x $cached ]] && { landside_direct_moves "$cached" || ! landside_direct_moves "$packaged"; }; then
    printf '%s\n' "$cached"
  elif [[ -x $packaged ]]; then
    printf '%s\n' "$packaged"
  else
    printf '%s\n' godot
  fi
}

landside_export_engine_features() {
  unset PUFFIN_CURSOR_FD_FIXED PUFFIN_WAYLAND_DISPLAYS PUFFIN_WAYLAND_RETARGET
  local executable
  executable=$(command -v -- "$1") || return 0
  executable=$(realpath -e -- "$executable") || return 0
  # Stock Godot 4.8 retains an fd per Wayland cursor image. Without
  # the fix, the game draws custom bitmaps as sprites.
  if landside_engine_has "$executable" cursor-fd-fixed; then
    export PUFFIN_CURSOR_FD_FIXED=1
  fi
  if landside_engine_has "$executable" wayland-displays; then
    export PUFFIN_WAYLAND_DISPLAYS=1
    if landside_engine_has "$executable" wayland-retarget; then
      export PUFFIN_WAYLAND_RETARGET=1
    fi
  fi
}
