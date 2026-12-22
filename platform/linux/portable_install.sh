#!/usr/bin/env bash
# Called by the portable launcher after the player chooses installation.
set -euo pipefail
umask 077

executable=$1
data_home=$2
[[ $executable == /* && -f $executable && $data_home == /* && $data_home != *$'\n'* ]]
directory="$data_home/puffin-bay-portable"
applications="$data_home/applications"
destination="$directory/Puffin-Bay.run"
desktop="$applications/io.puffinbay.Portable.desktop"
mkdir -p -- "$directory" "$applications"

staged_app=$(mktemp "$directory/.Puffin-Bay.XXXXXXXX")
staged_entry=
trap 'rm -f -- "$staged_app" "${staged_entry:-}"' EXIT
staged_entry=$(mktemp "$applications/.Puffin-Bay.XXXXXXXX")
install -m 755 -- "$executable" "$staged_app"

# The desktop-entry string and its quoted Exec argument each process backslashes.
path=${destination//%/%%}
path=${path//\\/\\\\\\\\}
path=${path//\"/\\\\\"}
path=${path//\$/\\\\\$}
path=${path//\`/\\\\\`}
cat >"$staged_entry" <<EOF
[Desktop Entry]
Type=Application
Name=Puffin Bay (Portable)
Comment=Play your Puffin Bay island
Exec="$path"
Icon=applications-games
Terminal=false
Categories=Game;
EOF
chmod 644 -- "$staged_entry"
mv -T -- "$staged_app" "$destination"
mv -T -- "$staged_entry" "$desktop"
