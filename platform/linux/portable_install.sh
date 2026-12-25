#!/usr/bin/env bash
# Called by the portable launcher after the player chooses installation.
set -euo pipefail
umask 077

executable=$1
data_home=$2
mode=${3:-desktop}
[[ $executable == /* && -f $executable && $data_home == /* && $data_home != *$'\n'* ]]
case "$mode" in
    desktop)
        directory="$data_home/puffin-bay-portable"
        desktop_id=io.puffinbay.Portable
        name='Landside (Portable)'
        ;;
    login)
        directory="$data_home/puffin-bay-portable-login"
        desktop_id=io.puffinbay.Portable.SignIn
        name='Landside (Portable Sign-in)'
        ;;
    *) exit 2 ;;
esac
destination="$directory/Puffin-Bay.run"
mkdir -p -- "$directory"

staged_app=$(mktemp "$directory/.Puffin-Bay.XXXXXXXX")
staged_entry=
trap 'rm -f -- "$staged_app" "${staged_entry:-}"' EXIT
install -m 755 -- "$executable" "$staged_app"
applications="$data_home/applications"
desktop="$applications/$desktop_id.desktop"
mkdir -p -- "$applications"
staged_entry=$(mktemp "$applications/.Puffin-Bay.XXXXXXXX")
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
mark="$root/build/island/assets/art/landside-mark.png"
if [[ ! -f "$mark" ]]; then mark="$root/game/assets/art/landside-mark.png"; fi
icon=applications-games
if [[ -f "$mark" ]]; then
    install -Dm644 -- "$mark" "$data_home/icons/hicolor/256x256/apps/landside.png"
    icon=landside
fi

# The desktop-entry string and its quoted Exec argument each process backslashes.
path=${destination//%/%%}
path=${path//\\/\\\\\\\\}
path=${path//\"/\\\\\"}
path=${path//\$/\\\\\$}
path=${path//\`/\\\\\`}
cat >"$staged_entry" <<EOF
[Desktop Entry]
Type=Application
Name=$name
Comment=Play your Landside island
Exec="$path"
Icon=$icon
Terminal=false
Categories=Game;
EOF
chmod 644 -- "$staged_entry"
mv -T -- "$staged_app" "$destination"
mv -T -- "$staged_entry" "$desktop"
