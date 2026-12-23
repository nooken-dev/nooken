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
        name='Puffin Bay (Portable)'
        ;;
    login)
        directory="$data_home/puffin-bay-portable-login"
        desktop_id=io.puffinbay.Portable.SignIn
        name='Puffin Bay (Portable Sign-in)'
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
Comment=Play your Puffin Bay island
Exec="$path"
Icon=applications-games
Terminal=false
Categories=Game;
EOF
chmod 644 -- "$staged_entry"
mv -T -- "$staged_app" "$destination"
mv -T -- "$staged_entry" "$desktop"
