set -euo pipefail
umask 077

revision=BUILD_REVISION
player_sha=PLAYER_SHA256
runtime_sha=RUNTIME_SHA256
target=PORTABLE_TARGET

. /etc/os-release
case "$target" in
    fedora45) distro=fedora; version=45; distribution='Fedora 45' ;;
    cachyos) distro=cachyos; version=; distribution=CachyOS ;;
    *) exit 2 ;;
esac
if [[ ${ID:-} != "$distro" || $(uname -m) != x86_64 || ( -n $version && ${VERSION_ID:-} != "$version" ) ]]; then
    printf 'This Nooken build requires %s on x86-64.\n' "$distribution" >&2
    exit 1
fi
login_action=
case "${1:-}" in
    --add-login-session) login_action=add ;;
    --remove-login-session) login_action=remove ;;
esac
if [[ -n $login_action && ($# != 1 || $EUID == 0) ]]; then
    echo 'Run the sign-in setup from your own account with one setup option.' >&2
    exit 2
fi
zip_tool=unzip
if [[ $distro == cachyos ]] && ! command -v unzip >/dev/null; then zip_tool=bsdtar; fi
tools=(realpath sha256sum "$zip_tool")
if [[ -n $login_action ]]; then
    tools+=(python3)
else
    tools+=(dbus-run-session flock tar)
    if [[ $distro == fedora ]]; then tools+=(bwrap glib-compile-schemas); fi
fi
for tool in "${tools[@]}"; do
    if ! command -v "$tool" >/dev/null; then
        printf 'Required command on %s: %s\n' "$distribution" "$tool" >&2
        exit 1
    fi
done

desktop_runtime=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
game_lock="$desktop_runtime/puffin-bay-portable.lock"
setup_lock="$desktop_runtime/puffin-bay-portable-setup.lock"
host_data=$(realpath -m -- "${XDG_DATA_HOME:-$HOME/.local/share}")
installed="$host_data/puffin-bay-portable/Puffin-Bay.run"
login_installed="$host_data/puffin-bay-portable-login/Puffin-Bay.run"
wayland=${WAYLAND_DISPLAY:-wayland-0}
if [[ $wayland != /* ]]; then
    wayland="$desktop_runtime/$wayland"
fi
backend=wayland
display_socket=$wayland
x11_authority=
if [[ -z $login_action && ( ! -S $wayland || ( $distro == cachyos && -z ${WAYLAND_DISPLAY:-} \
        && ${XDG_SESSION_TYPE:-} =~ ^(x11|tty)$ ) ) ]]; then
    if [[ $distro == cachyos && ${DISPLAY:-} =~ ^(unix)?:([0-9]+)(\.[0-9]+)?$ \
            && -S /tmp/.X11-unix/X${BASH_REMATCH[2]} ]]; then
        backend=x11
        display_socket=/tmp/.X11-unix/X${BASH_REMATCH[2]}
        x11_authority=${XAUTHORITY:-$HOME/.Xauthority}
    elif [[ $distro == cachyos && -t 0 && $(tty) =~ ^/dev/tty[0-9]+$ ]]; then
        backend=drm
        display_socket=
    else
        if [[ $distro == cachyos ]]; then
            echo 'Open Nooken from your local desktop or an active Linux console.' >&2
        else
            echo 'Open Nooken from your Wayland desktop.' >&2
        fi
        exit 1
    fi
fi

notify() {
    if command -v notify-send >/dev/null; then
        timeout 4s notify-send 'Nooken' "$1" || true
    fi
    printf '%s\n' "$1"
}

normal_launch=false
try_player=false
profile=
if [[ $0 == "$installed" || $0 == "$login_installed" ]]; then
    profile="${0%/*}/profile"
elif (($# == 0)); then
    try_player=true
fi
if (($# == 0)); then
    if $try_player && [[ -x $login_installed && -e $setup_lock ]] \
            && ! flock -n "$setup_lock" true; then
        exec "$login_installed"
    fi
    if [[ -n $display_socket ]]; then desktop_socket=$(stat -Lc '%d:%i' -- "$display_socket"); fi
    exec {launch_lock}>>"$game_lock"
    if ! flock -n "$launch_lock"; then
        notify 'Nooken (Portable) is already running in this account.' >&2
        exit 1
    fi
    normal_launch=true
    set -- --fullscreen
fi

session=$(mktemp -d /var/tmp/puffin-bay.XXXXXXXX)
choice_file="$session/launch-choice"
ready_file="$session/player-ready"
profile=${profile:-$session}
player_process=
cleanup() {
    if [[ -n $player_process ]]; then
        kill -TERM "$player_process" 2>/dev/null || true
        wait "$player_process" 2>/dev/null || true
    fi
    rm -rf -- "$session"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

extract_player() {
    local archive="$session/player.zip"
    "$0" --emit-payload player >"$archive"
    printf '%s  %s\n' "$player_sha" "$archive" | sha256sum --check --status
    if [[ $zip_tool == bsdtar ]]; then
        bsdtar -xf "$archive" -C "$session/player" "$@"
    else
        unzip -q "$archive" "$@" -d "$session/player"
    fi
    [[ $(<"$session/player/.revision") == "$revision" ]]
    rm -- "$archive"
}

login_files=(.revision 'platform/linux/portable/*' platform/linux/portable_install.sh
             platform/linux/desktop/graphical-session platform/linux/desktop/shortcuts.py
             build/island/assets/art/nooken-mark.png)
if [[ -n $login_action ]]; then
    extract_player "${login_files[@]}"
    if [[ $login_action == add ]]; then
        bash "$session/player/platform/linux/portable_install.sh" "$0" "$host_data" login
        /usr/bin/python3 -I "$session/player/platform/linux/portable/login_setup.py" add "$login_installed"
    else
        /usr/bin/python3 -I "$session/player/platform/linux/portable/login_setup.py" remove
    fi
    exit
fi

printf 'Preparing Nooken %.8s for this session.\n' "$revision"
mkdir -- "$session"/{config,player,project,run,runtime,tmp}
mkdir -p -- "$profile"/{cache,config,data,home,state}
extract_player
(
    cd -- "$session"
    "$0" --emit-payload runtime > runtime.tar.gz
    printf '%s  %s\n' "$runtime_sha" runtime.tar.gz | sha256sum --check --status
    tar -xzf runtime.tar.gz -C runtime
    rm -- runtime.tar.gz
)
sandbox=$(type -P bwrap || :)
if [[ -z $sandbox && -x $session/runtime/bin/bwrap ]]; then
    sandbox="$session/runtime/bin/bwrap"
fi
if [[ -z $sandbox ]]; then
    echo 'Nooken needs Bubblewrap to start a temporary session.' >&2
    exit 1
fi
overlay=()
if [[ -d $session/runtime/usr ]]; then
    overlay=(--overlay-src /usr --overlay-src "$session/runtime/usr" --ro-overlay /usr)
fi
if [[ $backend != wayland && ! -x $session/runtime/usr/bin/weston ]]; then
    echo 'This Nooken build is missing its local Wayland compositor.' >&2
    exit 1
fi
unset NOOKEN_PORTABLE_FIREFOX_MISSING
if [[ $distro == fedora ]]; then
    install -Dm755 -- "$session/runtime/puffin-firefox" "$profile/home/.local/bin/puffin-firefox"
    schemas="$session/runtime/usr/share/glib-2.0/schemas"
    cp -a --update=none -- /usr/share/glib-2.0/schemas/. "$schemas/"
    glib-compile-schemas "$schemas"
    mkdir -p -- "$profile/config/xdg-desktop-portal"
    printf '[preferred]\ndefault=gtk\n' > "$profile/config/xdg-desktop-portal/portals.conf"
else
    browser=$(type -P firefox || type -P cachy-browser || :)
    if [[ -n $browser ]]; then
        mkdir -p -- "$profile/home/.local/bin"
        shim="$profile/home/.local/bin/puffin-firefox"
        {
            printf '#!/usr/bin/env bash\nbrowser=%q\n' "$browser"
            cat <<'FIREFOX'
set -euo pipefail
unset DISPLAY WAYLAND_SOCKET
export MOZ_ENABLE_WAYLAND=1 GDK_BACKEND=wayland
# The Personal desktop uses the default profile when no separate one was requested.
profile=${NOOKEN_FIREFOX_PROFILE:-${XDG_DATA_HOME:-$HOME/.local/share}/puffin-bay/firefox/default}
if [[ ! -d $profile ]]; then
    mkdir -p -- "$profile"
    cat > "$profile/prefs.js" <<'PREFS'
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
PREFS
fi
exec "$browser" -no-remote -new-instance -profile "$profile" "$@"
FIREFOX
        } > "$shim"
        chmod 755 -- "$shim"
    else
        export NOOKEN_PORTABLE_FIREFOX_MISSING=1
    fi
fi
printf '[display.window]\nfullscreen_at_start = "on"\n' > "$session/config/portable.toml"

run_player() {
    (
        if [[ -n ${launch_lock:-} ]]; then exec {launch_lock}>&-; fi
        export WAYLAND_DISPLAY="$wayland" XDG_RUNTIME_DIR="$session/run"
        export NOOKEN_DESKTOP_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}" NOOKEN_DESKTOP_DATA_HOME="$host_data"
        export HOME="$profile/home" XDG_DATA_HOME="$profile/data" XDG_CONFIG_HOME="$profile/config"
        export XDG_CACHE_HOME="$profile/cache" XDG_STATE_HOME="$profile/state" TMPDIR="$session/tmp"
        export XDG_SESSION_TYPE=wayland PIPEWIRE_RUNTIME_DIR="$desktop_runtime"
        if [[ -z ${PULSE_SERVER:-} && -S "$desktop_runtime/pulse/native" ]]; then
            export PULSE_SERVER="unix:$desktop_runtime/pulse/native"
        fi
        unset WAYLAND_SOCKET
        unset NOOKEN_GAME_CONFIG_SOURCE NOOKEN_UPDATE_SCRIPT NOOKEN_PLAYER_HOME
        unset NOOKEN_COMPOSITOR_BUILD NOOKEN_USERDIR GSETTINGS_SCHEMA_DIR NOOKEN_PORTABLE_TRIAL NOOKEN_PORTABLE_CHOICE_FILE
        # Every profile inside the session is disposable, even on a renderer
        # retry after the first-launch choice or a launch with explicit flags.
        if [[ $profile == "$session" ]]; then export NOOKEN_PORTABLE_TRIAL=1; fi
        if $try_player && [[ ! -f $choice_file ]]; then
            export NOOKEN_PORTABLE_CHOICE_FILE="$choice_file"
        fi
        export NOOKEN_GAME_CONFIG="$session/config/portable.toml"
        export NOOKEN_PLAYER_BUILD="$session/player/build" NOOKEN_PLAYER_PREPARED=1
        export NOOKEN_PLAYER_READY="$ready_file"
        # Let the bundled launcher select the prepared runtime in build/engine.
        export NOOKEN_BUILD_REVISION="$revision"
        export NOOKEN_SOURCE_PROJECT="$session/project"
        if [[ $distro == cachyos && ${NOOKEN_RENDERER:-auto} == gl ]]; then
            # Keep the nested compositor on shared memory while Godot uses OpenGL.
            export NOOKEN_RENDER_NODE="${NOOKEN_RENDER_NODE:-none}"
        fi

        writable=(--bind "$session" "$session")
        if [[ $profile != "$session" ]]; then writable+=(--bind "$profile" "$profile"); fi
        display_mounts=()
        command=(bash "$session/player/scripts/launch/linux.sh" "$@")
        if [[ $backend != wayland ]]; then
            unset WAYLAND_DISPLAY
            command=(bash "$session/player/platform/linux/portable/weston-player.sh" "$backend" "${command[@]}")
        fi
        if [[ $backend == x11 ]]; then
            display_mounts+=(--ro-bind /tmp/.X11-unix /tmp/.X11-unix)
            unset XAUTHORITY
            if [[ -f $x11_authority ]]; then
                export XAUTHORITY="$session/x11-authority"
                display_mounts+=(--ro-bind "$x11_authority" "$XAUTHORITY")
            fi
        else
            unset DISPLAY XAUTHORITY
        fi
        exec "$sandbox" --die-with-parent --unshare-pid --ro-bind / / --dev-bind /dev /dev --proc /proc \
            "${writable[@]}" --bind "$session/tmp" /tmp "${display_mounts[@]}" "${overlay[@]}" \
            dbus-run-session -- "${command[@]}"
    ) <&0 &
    player_process=$!
    if $try_player; then
        # Confirm before the game opens a save. A stuck desktop portal may keep
        # the sandbox alive after the first-run window has closed.
        while kill -0 "$player_process" 2>/dev/null; do
            if [[ -f $choice_file ]]; then
                choice=$(<"$choice_file")
                if [[ $choice == install ]]; then
                    kill -TERM "$player_process" 2>/dev/null || true
                    break
                elif [[ $choice == trial ]]; then
                    break
                fi
            fi
            sleep .15
        done
    fi
    status=0
    wait "$player_process" || status=$?
    player_process=
}

choice=
run_player "$@"
if $normal_launch && [[ ${NOOKEN_RENDERER:-auto} == auto && $choice != install && ! -f $ready_file ]] \
        && ((status == 134 || status == 139)); then
    printf 'Vulkan stopped during startup. Retrying with OpenGL.\n' >&2
    NOOKEN_RENDERER=gl run_player "$@"
fi
if $normal_launch && $try_player && [[ -f $choice_file && $(<"$choice_file") == install ]]; then
    # Run setup from a verified extraction that was never writable by the game.
    cleanup
    session=$(mktemp -d /var/tmp/puffin-bay.XXXXXXXX)
    extract_player "${login_files[@]}"
    bash "$session/player/platform/linux/portable_install.sh" "$0" "$host_data" login
    # Package downloads can outlast the desktop session. Only the running game
    # needs the game lock, and one registration can run at a time.
    exec {registration_lock}>>"$setup_lock"
    registration_status=0
    flock -n "$registration_lock" || registration_status=$?
    exec {launch_lock}>&-
    if ((registration_status == 0)); then
        notify 'Setting up Nooken sign-in. Wait for confirmation before signing out.' {registration_lock}>&-
        setup=add-graphical
        if [[ $backend == drm ]]; then setup=add; fi
        if /usr/bin/python3 -I "$session/player/platform/linux/portable/login_setup.py" \
                "$setup" "$login_installed" {registration_lock}>&-; then
            message='Sign out and choose Nooken (Portable) from the sign-in session menu.'
        else
            message='Nooken is in your app menu. Open the downloaded file again to retry sign-in setup.'
        fi
        notify "$message" {registration_lock}>&-
    fi
    exec {registration_lock}>&-
    cleanup
    trap - EXIT
    if [[ -z $display_socket || $(stat -Lc '%d:%i' -- "$display_socket" 2>/dev/null) == "$desktop_socket" ]] \
            && flock -n "$game_lock" true; then
        exec "$login_installed"
    fi
    exit 0
fi
exit "$status"
