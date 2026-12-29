#!/usr/bin/env bash
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
stage="$work/source"
mkdir -p "$stage"

git ls-files -z -- LICENSE game platform/bridge platform/linux platform/window-manager \
  scripts/launch scripts/stage-extras.sh tests/game/update_smoke.gd \
  | tar -cf - --null -T - | tar -xf - -C "$stage"
# The Linux bridge embeds these files even when optional plugins are disabled.
moon_metadata=plugins/plugins/moon/godot
install -D -m 644 -t "$stage/$moon_metadata" "$moon_metadata/catalog.json" "$moon_metadata/areas.json"
install -D -m 644 -t "$stage/plugins/scripts" plugins/scripts/package_tutorial.py
cp -R plugins/plugins/tutorial "$stage/plugins/plugins/tutorial"
git rev-parse HEAD > "$stage/.revision"

source_zip="$work/nooken-source.zip"
linux_zip="$work/nooken-linux-x86_64.zip"
(cd "$stage" && zip -qr "$source_zip" .revision LICENSE game platform plugins scripts tests)

# Write the executables before their capability markers for older unpackers.
zip -q -MM "$linux_zip" build/engine/godot build/engine/godot-run
(cd "$stage" && zip -qr "$linux_zip" .revision LICENSE scripts/launch platform/linux tests/game/update_smoke.gd)
zip -qr "$linux_zip" build \
  -x 'build/engine/godot' 'build/engine/godot-run' 'build/island/.godot/editor/*' \
     'build/import.log' 'build/compositor/*.c' 'build/compositor/*.h' 'build/island/plugins/external/*'

mkdir -p dist
mv -- "$source_zip" "$linux_zip" "$stage/LICENSE" dist/
