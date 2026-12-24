#!/usr/bin/env bash
set -euo pipefail

if (($# < 3 || $# > 4)); then
    echo "Usage: bash $0 player.zip runtime.tar.gz output.run [fedora45|cachyos]" >&2
    exit 2
fi
target=${4:-fedora45}
case "$target" in
    fedora45) cachyos=0 ;;
    cachyos) cachyos=1 ;;
    *) printf 'Unknown portable target: %s\n' "$target" >&2; exit 2 ;;
esac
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
sed -e "s/^revision=BUILD_REVISION$/revision=$revision/" \
    -e "s/^player_sha=PLAYER_SHA256$/player_sha=$player_hash/" \
    -e "s/^runtime_sha=RUNTIME_SHA256$/runtime_sha=$runtime_hash/" \
    -e "s/^target=PORTABLE_TARGET$/target=$target/" "$source/launcher.sh" > launcher.embedded.sh
bash -n launcher.embedded.sh
cc -std=c17 -Os -Wall -Wextra -Werror -s -Wl,-z,relro,-z,now \
    -DPUFFIN_REVISION=\""${revision:0:8}"\" -DPUFFIN_CACHYOS="$cachyos" \
    "$source/launcher.c" "$source/payload.S" -o Puffin-Bay.run
install -m 755 -- Puffin-Bay.run "$output"
file "$output"
sha256sum "$output"
