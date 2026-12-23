set -euo pipefail
umask 077

revision=BUILD_REVISION
player_sha=PLAYER_SHA256
runtime_sha=RUNTIME_SHA256

. /etc/os-release
if [[ ${ID:-} != fedora || ${VERSION_ID:-} != 45 || $(uname -m) != x86_64 ]]; then
    echo 'This Puffin Bay build requires Fedora 45 on x86-64.' >&2
    exit 1
fi
login_action=
case "${1:-}" in
    --add-login-session) login_action=add ;;
    --remove-login-session) login_action=remove ;;
esac
if [[ -n $login_action && ($# != 1 || $EUID == 0) ]]; then
    echo 'Run the sign-in setup from your Fedora account with one setup option.' >&2
    exit 2
fi
tools=(realpath sha256sum unzip)
if [[ -n $login_action ]]; then
    tools+=(python3)
else
    tools+=(bwrap dbus-run-session flock glib-compile-schemas tar)
fi
for tool in "${tools[@]}"; do
    if ! command -v "$tool" >/dev/null; then
        printf 'Required Fedora command missing: %s\n' "$tool" >&2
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
if [[ -z $login_action && ! -S $wayland ]]; then
    echo 'Open Puffin Bay from your Wayland desktop.' >&2
    exit 1
fi

notify() {
    if command -v notify-send >/dev/null; then
        timeout 4s notify-send 'Puffin Bay' "$1" || true
    fi
    printf '%s\n' "$1"
}

if (($# == 0)); then
    if [[ $0 != "$installed" && $0 != "$login_installed" && -x $login_installed && -e $setup_lock ]] \
            && ! flock -n "$setup_lock" true; then
        exec "$login_installed"
    fi
    desktop_socket=$(stat -Lc '%d:%i' -- "$wayland")
    exec {launch_lock}>>"$game_lock"
    if ! flock -n "$launch_lock"; then
        notify 'Puffin Bay (Portable) is already running in this account.' >&2
        exit 1
    fi
fi

session=$(mktemp -d /var/tmp/puffin-bay.XXXXXXXX)
choice_file="$session/launch-choice"
ready_file="$session/player-ready"
profile="$session"
normal_launch=false
try_player=false
if [[ $0 == "$installed" || $0 == "$login_installed" ]]; then
    profile="${0%/*}/profile"
elif (($# == 0)); then
    try_player=true
fi
if (($# == 0)); then
    normal_launch=true
    set -- --fullscreen
fi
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
    unzip -q "$archive" "$@" -d "$session/player"
    [[ $(<"$session/player/.revision") == "$revision" ]]
    rm -- "$archive"
}

login_files=(.revision 'platform/linux/portable/*' platform/linux/portable_install.sh)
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

printf 'Preparing Puffin Bay %.8s for this session.\n' "$revision"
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
install -Dm755 -- "$session/runtime/puffin-firefox" "$profile/home/.local/bin/puffin-firefox"
schemas="$session/runtime/usr/share/glib-2.0/schemas"
cp -a --update=none -- /usr/share/glib-2.0/schemas/. "$schemas/"
glib-compile-schemas "$schemas"
mkdir -p -- "$profile/config/xdg-desktop-portal"
printf '[preferred]\ndefault=gtk\n' > "$profile/config/xdg-desktop-portal/portals.conf"
printf '[display.window]\nfullscreen_at_start = "on"\n' > "$session/config/portable.toml"

run_player() {
    (
        if [[ -n ${launch_lock:-} ]]; then exec {launch_lock}>&-; fi
        export WAYLAND_DISPLAY="$wayland" XDG_RUNTIME_DIR="$session/run"
        export HOME="$profile/home" XDG_DATA_HOME="$profile/data" XDG_CONFIG_HOME="$profile/config"
        export XDG_CACHE_HOME="$profile/cache" XDG_STATE_HOME="$profile/state" TMPDIR="$session/tmp"
        export XDG_SESSION_TYPE=wayland PIPEWIRE_RUNTIME_DIR="$desktop_runtime"
        if [[ -z ${PULSE_SERVER:-} && -S "$desktop_runtime/pulse/native" ]]; then
            export PULSE_SERVER="unix:$desktop_runtime/pulse/native"
        fi
        unset DISPLAY XAUTHORITY WAYLAND_SOCKET
        unset PUFFIN_GAME_CONFIG_SOURCE PUFFIN_UPDATE_SCRIPT PUFFIN_PLAYER_HOME
        unset PUFFIN_COMPOSITOR_BUILD PUFFIN_USERDIR GSETTINGS_SCHEMA_DIR PUFFIN_PORTABLE_TRIAL PUFFIN_PORTABLE_CHOICE_FILE
        if $try_player && [[ ! -f $choice_file ]]; then
            export PUFFIN_PORTABLE_TRIAL=1 PUFFIN_PORTABLE_CHOICE_FILE="$choice_file"
        fi
        export PUFFIN_GAME_CONFIG="$session/config/portable.toml"
        export PUFFIN_PLAYER_BUILD="$session/player/build" PUFFIN_PLAYER_PREPARED=1
        export PUFFIN_PLAYER_READY="$ready_file"
        export PUFFIN_BUILD_REVISION="$revision" GODOT="$session/player/build/engine/godot"
        export PUFFIN_SOURCE_PROJECT="$session/project"

        writable=(--bind "$session" "$session")
        if [[ $profile != "$session" ]]; then writable+=(--bind "$profile" "$profile"); fi
        exec bwrap --die-with-parent --unshare-pid --ro-bind / / --dev-bind /dev /dev --proc /proc \
            "${writable[@]}" --bind "$session/tmp" /tmp \
            --overlay-src /usr --overlay-src "$session/runtime/usr" --ro-overlay /usr \
            dbus-run-session -- bash "$session/player/linux/run.sh" "$@"
    ) &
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
if $normal_launch && [[ ${PUFFIN_RENDERER:-auto} == auto && $choice != install && ! -f $ready_file ]] \
        && ((status == 134 || status == 139)); then
    printf 'Vulkan stopped during startup. Retrying with OpenGL.\n' >&2
    PUFFIN_RENDERER=gl run_player "$@"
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
        notify 'Setting up Fedora sign-in. Wait for confirmation before signing out.' {registration_lock}>&-
        if /usr/bin/python3 -I "$session/player/platform/linux/portable/login_setup.py" \
                add-graphical "$login_installed" {registration_lock}>&-; then
            message='Sign out and choose Puffin Bay (Portable) from the gear menu at Fedora sign-in.'
        else
            message='Puffin Bay is in your app menu. Open the downloaded file again to retry Fedora sign-in setup.'
        fi
        notify "$message" {registration_lock}>&-
    fi
    exec {registration_lock}>&-
    cleanup
    trap - EXIT
    if [[ $(stat -Lc '%d:%i' -- "$wayland" 2>/dev/null) == "$desktop_socket" ]] && flock -n "$game_lock" true; then
        exec "$login_installed"
    fi
    exit 0
fi
exit "$status"
