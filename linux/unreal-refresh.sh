# Match Godot's private Wayland output cadence. Respect explicit overrides and
# leave wlroots' 60 Hz default intact if the host has no readable current mode.
if [[ -z ${PUFFIN_APP_HZ:-} && -n ${WAYLAND_DISPLAY:-} ]] && command -v wayland-info >/dev/null; then
  hz=$(LC_ALL=C timeout 2s wayland-info 2>/dev/null | awk '
    /refresh:/ { hz=$0; sub(/^.*refresh: /, "", hz); hz=int(hz + 0.5) }
    /flags:.*current/ && hz >= 30 && !found { print (hz > 240 ? 240 : hz); found=1 }
  ' || :)
  if [[ -n $hz ]]; then export PUFFIN_APP_HZ=$hz; fi
  unset hz
fi
