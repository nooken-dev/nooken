#!/usr/bin/env bash
# Run as the account that will play Nooken. Only OS setup uses sudo.
set -euo pipefail

help() {
  cat <<'HELP'
Usage: bash platform/linux/install.sh [--mode alongside|login|dedicated] [--allow-unsupported-gpu]
       bash platform/linux/install.sh --restore-desktop | --remove-login-session
       bash platform/linux/install.sh --omarchy-boot-art [--disk-unlock-sign-in]
       bash platform/linux/install.sh --restore-omarchy-boot-art

With no mode, prepare and open the game for its first-run choice.
Alongside adds the Nooken launcher to the existing desktop.
Login also registers Nooken with Wayland session pickers without changing boot.
Dedicated sets the next boot to start a locked Nooken session.
Explicit modes prepare the installation and return to the terminal.
Restore selects the previous boot target for the next boot.
Omarchy boot art changes the drive-unlock logo on Omarchy 4.6's Quickshell boot splash.
Disk unlock sign-in opens Nooken Dedicated directly after interactive LUKS2 unlock.
HELP
}

fail() { printf 'Nooken setup: %s\n' "$*" >&2; exit 1; }
mode=prompt
gpu=()
disk_sign_in=()
while (($#)); do
  case "$1" in
    --mode)
      [[ ${2:-} == alongside || ${2:-} == login || ${2:-} == dedicated ]] || fail "Choose alongside, login or dedicated."
      mode=$2
      shift
      ;;
    --restore-desktop) mode=restore ;;
    --remove-login-session) mode=remove-login ;;
    --omarchy-boot-art) mode=boot-art ;;
    --restore-omarchy-boot-art) mode=restore-boot-art ;;
    --disk-unlock-sign-in) disk_sign_in=(--disk-unlock-sign-in) ;;
    --allow-unsupported-gpu) gpu=(--allow-unsupported-gpu) ;;
    -h|--help) help; exit ;;
    *) fail "Unknown argument $1. See --help." ;;
  esac
  shift
done
[[ $mode == dedicated || ${#gpu[@]} == 0 ]] || fail "The GPU option requires dedicated mode."
[[ $mode == boot-art || ${#disk_sign_in[@]} == 0 ]] || fail "Use --disk-unlock-sign-in with --omarchy-boot-art."
[[ $EUID != 0 ]] || fail "Run this as the Linux account that will play."
[[ $(uname -m) == x86_64 && -r /etc/os-release ]] || fail "Use an x86-64 Linux installation."
if [[ $mode != prompt && $mode != alongside ]]; then
  [[ ! -d /mnt/wslg && -z ${WSL_DISTRO_NAME:-} && -z ${WSL_INTEROP:-} ]] ||
    fail "Session setup needs a native Linux installation. Choose alongside in WSL."
  [[ -d /run/systemd/system ]] || fail "Session setup needs systemd."
fi

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source_tree=$(cd -- "$here/../.." && pwd)
root="$HOME/.local/opt/nooken/player"
bindir="$HOME/.local/bin"
mode_file="$HOME/.config/nooken/install-mode"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
apps="$data_home/applications"
export PATH="$HOME/.cargo/bin:$bindir:$PATH"
umask 077

record_mode() {
  mkdir -p -- "$(dirname -- "$mode_file")"
  local marker
  marker=$(mktemp -- "$mode_file.XXXXXX")
  printf '%s\n' "$1" > "$marker"
  mv -fT -- "$marker" "$mode_file"
}

if [[ $mode == remove-login ]]; then
  sudo /usr/bin/python3 -I "$here/desktop/configure.py" remove-login
  printf 'The Nooken login entry is removed. The app and saves are unchanged.\n'
  exit
fi

if [[ $mode == restore ]]; then
  sudo /usr/bin/python3 -I "$here/desktop/configure.py" restore
  record_mode alongside
  printf 'The previous boot target is selected. Reboot when ready.\n'
  exit
fi

if [[ $mode == boot-art || $mode == restore-boot-art ]]; then
  sudo /usr/bin/python3 -I "$here/desktop/configure.py" "$mode" "${disk_sign_in[@]}"
  if [[ $mode == boot-art ]]; then
    printf 'The Nooken banner is ready for the next boot.\n'
  else
    printf 'The Omarchy banner is ready for the next boot.\n'
  fi
  exit
fi

# shellcheck disable=SC1091
. /etc/os-release
case "${ID:-}" in
  omarchy) distro=omarchy ;;
  arch|cachyos) distro=arch ;;
  ubuntu|pop)
    [[ ${VERSION_ID:-} =~ ^[0-9]+\.[0-9]+$ ]] ||
      fail "Cannot determine the Ubuntu or Pop!_OS version."
    printf '24.04\n%s\n' "$VERSION_ID" | sort -V -C ||
      fail "Use Ubuntu or Pop!_OS 24.04 or newer."
    distro=ubuntu ;;
  fedora)
    [[ ${VERSION_ID:-} =~ ^[0-9]+$ && $VERSION_ID -ge 45 && ! -e /run/ostree-booted ]] ||
      fail "Use Fedora Workstation 45 or newer with DNF."
    distro=fedora ;;
  *) fail "Use Omarchy, Arch Linux, CachyOS, Fedora Workstation 45+, Ubuntu 24.04+ or Pop!_OS 24.04+." ;;
esac

install_packages() {
  if [[ $distro == ubuntu ]]; then
    sudo apt-get update
    sudo apt-get install --no-install-recommends -- "$@"
  elif [[ $distro == fedora ]]; then
    sudo dnf install -- "$@"
  else
    # Use the existing package databases. An Arch system upgrade is separate.
    sudo pacman -S --needed -- "$@"
  fi
}

build_packages() {
  if [[ $distro == ubuntu ]]; then
    install_packages build-essential pkg-config git patch curl ca-certificates unzip \
      libffi-dev libexpat1-dev libwayland-dev libwayland-bin wayland-protocols libdrm-dev libpixman-1-dev \
      libxkbcommon-dev libpam0g-dev xkb-data xwayland libegl-dev libgles-dev libgbm-dev \
      libpipewire-0.3-dev libspa-0.2-dev libclang-dev \
      libvulkan1 mesa-vulkan-drivers libegl1 libgl1 libgl1-mesa-dri libpulse0 libasound2t64 libmpv2 \
      libdecor-0-plugin-1-cairo fonts-dejavu-core dbus-daemon xdg-utils python3 python3-gi \
      gir1.2-gtk-3.0 rsync foot udisks2
  elif [[ $distro == fedora ]]; then
    install_packages gcc gcc-c++ make pkgconf-pkg-config git patch curl ca-certificates unzip \
      libffi-devel expat-devel wayland-devel wayland-protocols-devel libdrm-devel pixman-devel \
      libxkbcommon-devel pam-devel xkeyboard-config xorg-x11-server-Xwayland libglvnd-devel \
      mesa-libgbm-devel pipewire-devel clang-devel vulkan-loader mesa-vulkan-drivers mesa-dri-drivers \
      pulseaudio-libs alsa-lib mpv-libs libdecor dejavu-sans-fonts dbus-daemon xdg-utils \
      python3 python3-gobject gtk3 rsync foot udisks2
  else
    install_packages base-devel git clang curl ca-certificates unzip libffi expat wayland \
      wayland-protocols libdrm pixman libxkbcommon pam xkeyboard-config xorg-xwayland libglvnd \
      libpipewire vulkan-icd-loader mesa libpulse alsa-lib mpv libdecor ttf-dejavu dbus \
      xdg-utils python python-gobject gtk3 rsync foot udisks2
  fi
}

prepare_rust() {
  local version=
  if command -v rustc >/dev/null; then
    read -r _ version _ < <(rustc --version 2>/dev/null) || true
  fi
  if [[ -n $version ]] && printf '1.94.0\n%s\n' "$version" | sort -V -C; then return; fi
  if command -v rustup >/dev/null; then
    rustup toolchain install 1.94.0 --profile minimal
  else
    local url=https://static.rust-lang.org/rustup/dist/x86_64-unknown-linux-gnu/rustup-init
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --connect-timeout 20 "$url" -o "$scratch/rustup-init"
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --connect-timeout 20 "$url.sha256" -o "$scratch/rust-sha"
    read -r version _ < "$scratch/rust-sha"
    printf '%s  %s\n' "$version" "$scratch/rustup-init" | sha256sum -c -
    chmod u+x "$scratch/rustup-init"
    "$scratch/rustup-init" -y --profile minimal --default-toolchain 1.94.0 --no-modify-path
  fi
  export RUSTUP_TOOLCHAIN=1.94.0
  printf '%s\n' "$RUSTUP_TOOLCHAIN" > "$root/rust-toolchain"
}

prepare_godot() {
  local engine="${1:-godot}"
  if [[ -x "$root/engine/godot" && -z ${1:-} ]]; then engine="$root/engine/godot"; fi
  if command -v "$engine" >/dev/null && [[ $("$engine" --version) == 4.8.* ]]; then
    engine=$(realpath -- "$(command -v "$engine")")
    install -d -- "$root/engine"
    if [[ $engine != "$root/engine/godot" ]]; then ln -sfnT -- "$engine" "$root/engine/godot"; fi
  else
    # Match the checked Godot build used in dev-player.yml.
    local asset=Godot_v4.8-stable_linux.x86_64
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --connect-timeout 20 \
      "https://github.com/godotengine/godot/releases/download/4.8-stable/$asset.zip" -o "$scratch/godot.zip"
    printf '%s  %s\n' df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893 "$scratch/godot.zip" |
      sha256sum -c -
    unzip -q "$scratch/godot.zip" -d "$scratch"
    if [[ -L "$root/engine/godot" ]]; then unlink "$root/engine/godot"; fi
    install -Dm755 -- "$scratch/$asset" "$root/engine/godot"
  fi
  # Match desktop/start-player. An installer fallback must not pin the
  # initial update smoke test to the editor when play will use a template.
  if [[ -n ${GODOT:-} ]]; then
    export GODOT="$root/engine/godot"
  else
    export PATH="$root/engine:$PATH"
  fi
}

install -d -- "$root"
root=$(realpath -- "$root")
export NOOKEN_PLAYER_HOME="$root"
if [[ ! -x "$root/current/build/island/bin/nooken-lock" ]]; then
  [[ -f "$source_tree/game/project.godot" && ( -e "$source_tree/.git" || -f "$source_tree/.revision" ) ]] ||
    fail "Start setup from a verified Nooken release or a committed checkout."
  build_packages
  scratch=$(mktemp -d)
  trap 'rm -rf -- "$scratch"' EXIT
  prepare_rust
  setup_engine=${GODOT:-}
  if [[ $mode == dedicated && -z ${GODOT:-} ]]; then
    engine_cache="${XDG_CACHE_HOME:-$HOME/.cache}/nooken/wayland-engine/godot-4.8"
    if [[ ! -x $engine_cache ||
          ! -f $engine_cache.wayland-retarget || $engine_cache -nt $engine_cache.wayland-retarget ||
          ! -f $engine_cache.wayland-wakeup || $engine_cache -nt $engine_cache.wayland-wakeup ]]; then
      if [[ $distro != arch && $distro != omarchy ]]; then install_packages scons python3-zstandard
      else install_packages scons python-zstandard
      fi
      bash "$here/build-godot.sh"
    fi
    setup_engine="$engine_cache"
  fi
  prepare_godot "$setup_engine"
  bash "$source_tree/scripts/launch/play.sh" --prepare
fi

install -d -- "$bindir" "$apps"
install -m 755 -- "$here/desktop/start-player" "$bindir/nooken"
mark="$source_tree/game/assets/art/nooken-mark.png"
if [[ ! -f "$mark" ]]; then mark="$source_tree/build/island/assets/art/nooken-mark.png"; fi
install -Dm644 -- "$mark" "$data_home/icons/hicolor/256x256/apps/nooken.png"
bash "$here/lock/install-command.sh" "$root/current/build/island/bin/nooken-lock"
python3 -I - "$bindir/nooken" "$apps/nooken.desktop" <<'PY'
from pathlib import Path
import sys

program = sys.argv[1]
quoted = ''.join('\\' + char if char in '\\"$`' else char for char in program)
command = '"' + quoted.replace('\\', '\\\\').replace('%', '%%') + '"'
Path(sys.argv[2]).write_text(
    f"[Desktop Entry]\nType=Application\nName=Nooken\nExec={command}\n"
    "Icon=nooken\nTerminal=false\nCategories=Game;\n", encoding="utf-8")
PY

case "$mode" in
  dedicated|login)
    # The compositor starts the branded locker before it displays the game.
    if [[ $("$bindir/nooken-lock" --help 2>&1) != *--boot-lock* ]]; then
      fail "Update the installed Nooken player, then retry boot setup."
    fi
    desktop_packages=(sway swaybg swayidle swaylock brightnessctl wireplumber fuzzel
                      xdg-desktop-portal xdg-desktop-portal-gtk wl-clipboard wtype)
    case "$distro" in
      ubuntu) desktop_packages+=(python3-dbus pipewire-pulse) ;;
      fedora) desktop_packages+=(python3-dbus pipewire-pulseaudio) ;;
      *) desktop_packages+=(python-dbus pipewire-pulse) ;;
    esac
    # On Ubuntu the root helper preserves the display-manager alias when apt enables greetd.
    if [[ $mode == dedicated && $distro != ubuntu ]]; then desktop_packages+=(greetd); fi
    install_packages "${desktop_packages[@]}"
    if [[ -d /sys/module/nvidia ]]; then gpu=(--allow-unsupported-gpu); fi
    if [[ $mode == login ]]; then
      sudo /usr/bin/python3 -I "$here/desktop/configure.py" login "$(id -un)" "$distro" "${gpu[@]}"
      record_mode alongside
      printf 'Choose Nooken in your Wayland login picker, or run ~/.local/bin/nooken on your desktop.\n'
      exit
    fi
    sudo /usr/bin/python3 -I "$here/desktop/configure.py" install "$(id -un)" "$distro" "${gpu[@]}"
    record_mode dedicated
    printf 'Nooken will open at the next boot. Use your Linux account password to unlock.\n'
    ;;
  alongside)
    if [[ $(/usr/bin/systemctl get-default 2>/dev/null || true) == nooken-desktop.target ]]; then
      sudo /usr/bin/python3 -I "$here/desktop/configure.py" restore
    fi
    record_mode alongside
    printf 'Open Nooken from your apps menu or run %s/nooken.\n' "$bindir"
    ;;
  prompt)
    if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
      printf 'Open Nooken from your apps menu once signed in to a Wayland desktop.\n'
    else
      "$bindir/nooken"
    fi
    ;;
esac
