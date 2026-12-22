#!/usr/bin/env bash
set -euo pipefail

if (($# != 3)); then
    echo "Usage: bash $0 player.zip fedora45-runtime.tar.gz output.run" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
player=$(realpath -e -- "$1")
runtime=$(realpath -e -- "$2")
output=$(realpath -m -- "$3")
revision=$(unzip -p "$player" .revision)
[[ $revision =~ ^[0-9a-f]{40}$ ]]
read -r player_hash _ < <(sha256sum "$player")
read -r runtime_hash _ < <(sha256sum "$runtime")

build=$(mktemp -d)
trap 'rm -rf -- "$build"' EXIT
cd -- "$build"
ln -s -- "$player" player.zip
ln -s -- "$runtime" runtime.tar.gz
sed -e "s/BUILD_REVISION/$revision/" -e "s/PLAYER_SHA256/$player_hash/" \
    -e "s/RUNTIME_SHA256/$runtime_hash/" "$source/launcher.sh" > launcher.embedded.sh
bash -n launcher.embedded.sh
cc -std=c17 -Os -Wall -Wextra -Werror -s -Wl,-z,relro,-z,now \
    -DPUFFIN_REVISION=\""${revision:0:8}"\" "$source/launcher.c" "$source/payload.S" -o Puffin-Bay.run
install -m 755 -- Puffin-Bay.run "$output"
file "$output"
sha256sum "$output"
