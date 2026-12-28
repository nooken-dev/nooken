#!/usr/bin/env bash
# Source from linux.sh and the Linux release job. Capability markers belong
# to the exact executable that was built, including when a launcher links it.

nooken_wayland_capabilities=(cursor-fd-fixed wayland-displays wayland-companions wayland-focus wayland-retarget wayland-wakeup)

nooken_engine_has() {
  local binary=$1 marker="$1.$2"
  [[ -f $binary && -x $binary && -f $marker && ! $binary -nt $marker ]]
}

# Only use a release template built with the full set of current patches.
# The sibling editor's markers say nothing about this executable.
nooken_engine_current() {
  local binary=$1 capability
  if [[ -L $binary ]]; then binary=$(realpath -e -- "$binary") || return 1; fi
  for capability in "${nooken_wayland_capabilities[@]}" nooken-env; do
    nooken_engine_has "$binary" "$capability" || return 1
  done
}

nooken_package_engine() {
  local source=$1 target=$2 capability
  local capabilities=("${nooken_wayland_capabilities[@]}")
  if [[ -L $source ]]; then source=$(realpath -e -- "$source") || return 1; fi
  # Only legacy editors can predate the current environment variable names.
  if [[ $target == *-run ]] || nooken_engine_has "$source" nooken-env; then capabilities+=(nooken-env); fi
  for capability in "${capabilities[@]}"; do
    if ! nooken_engine_has "$source" "$capability"; then
      echo "Missing or outdated Godot capability: $capability" >&2
      return 1
    fi
  done
  install -Dm755 -p -- "$source" "$target" || return 1
  for capability in "${capabilities[@]}"; do
    install -m644 -p -- "$source.$capability" "$target.$capability" || return 1
  done
}

nooken_direct_moves() {
  nooken_engine_has "$1" wayland-displays && nooken_engine_has "$1" wayland-retarget
}

# An explicit executable always wins. Prepared players can use either
# patched template, including when only the package has one.
nooken_choose_engine() {
  local cached=$1 packaged=$2 role=${3:-editor} base
  if [[ -n ${GODOT:-} ]]; then
    printf '%s\n' "$GODOT"
    return
  fi
  if [[ $role == player ]]; then
    for base in "$cached" "$packaged"; do
      if [[ -n $base ]] && nooken_engine_current "$base-run"; then
        printf '%s\n' "$base-run"
        return
      fi
    done
  fi
  # Keep a private editor unless the package adds direct fullscreen moves
  # or the independent shutdown signal. Older installations have no template.
  if nooken_direct_moves "$packaged" && {
    ! nooken_direct_moves "$cached" ||
    { nooken_engine_has "$packaged" wayland-wakeup && ! nooken_engine_has "$cached" wayland-wakeup; }
  }; then
    printf '%s\n' "$packaged"
  elif [[ -x $cached ]]; then
    printf '%s\n' "$cached"
  elif [[ -x $packaged ]]; then
    printf '%s\n' "$packaged"
  else
    printf '%s\n' godot
  fi
}

nooken_export_engine_features() {
  unset NOOKEN_CURSOR_FD_FIXED NOOKEN_WAYLAND_DISPLAYS NOOKEN_WAYLAND_RETARGET
  local executable
  executable=$(command -v -- "$1") || return 0
  executable=$(realpath -e -- "$executable") || return 0
  # Stock Godot 4.8 retains an fd per Wayland cursor image. Without
  # the fix, the game draws custom bitmaps as sprites.
  if nooken_engine_has "$executable" cursor-fd-fixed; then
    export NOOKEN_CURSOR_FD_FIXED=1
  fi
  if nooken_engine_has "$executable" wayland-displays; then
    export NOOKEN_WAYLAND_DISPLAYS=1
    if nooken_engine_has "$executable" wayland-retarget; then
      export NOOKEN_WAYLAND_RETARGET=1
    fi
  fi
}

nooken_software_virtio_only() {
  local drm=${1:-/sys/class/drm} node device features
  local found_device=false
  for node in "$drm"/renderD*/device; do
    [[ -d $node ]] || continue
    local found_virtio=false
    # DRM can expose the VirtIO transport as a child of its PCI device.
    for device in "$node" "$node"/virtio[0-9]*; do
      [[ -L $device/driver && $(readlink -- "$device/driver") == */virtio_gpu ]] || continue
      [[ -r $device/features ]] || return 1
      IFS= read -r features < "$device/features" || return 1
      # The kernel lists bits in ascending order. Keep Vulkan if VirGL
      # (bit 0) or accelerated context initialization (bit 4) is available.
      [[ $features =~ ^0[01]{3}0[01]*$ ]] || return 1
      found_virtio=true
      break
    done
    $found_virtio || return 1
    found_device=true
  done
  $found_device
}
