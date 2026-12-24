#!/usr/bin/env bash
set -euo pipefail

backend=$1
shift
options=(--backend="${backend}-backend.so" --shell=kiosk-shell.so --no-config --socket=puffin-portable --idle-time=0)
if [[ $backend == x11 ]]; then
    # Weston defaults to a 1024×600 output even when its X11 window is fullscreen.
    # Match the X screen so the game can honor its minimum window size.
    if ! read -r width height < <(LC_ALL=C /usr/bin/xrandr --current | awk '/^Screen / { print $8, $10 + 0; exit }') \
            || [[ ! $width =~ ^[1-9][0-9]*$ || ! $height =~ ^[1-9][0-9]*$ ]]; then
        echo 'Puffin Bay could not determine the current X11 screen size.' >&2
        exit 1
    fi
    options+=(--fullscreen --width="$width" --height="$height")
fi

# Weston needs the hosting X11 display or active VT. Only its private Wayland
# socket is passed to the game, which can then use the regular Linux player.
/usr/bin/weston "${options[@]}" <&0 &
compositor=$!
cleanup() {
    kill -TERM "$compositor" 2>/dev/null || true
    wait "$compositor" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

export WAYLAND_DISPLAY=puffin-portable
unset DISPLAY XAUTHORITY
socket="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
for ((attempt = 0; attempt < 100; attempt++)); do
    if [[ -S $socket ]]; then
        "$@"
        exit
    fi
    if ! kill -0 "$compositor" 2>/dev/null; then break; fi
    sleep .1
done
echo 'Puffin Bay could not start its local Wayland compositor.' >&2
exit 1
