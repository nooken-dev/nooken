#!/usr/bin/env bash
# Synchronize build-time extensions and test resources into a prepared Godot project.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
project=$(cd -- "$1" && pwd -P)
selection=$2
qa=$3
source=${NOOKEN_PLUGIN_SOURCE:-$repo/plugins/plugins}
known=(christmas office moon snapmaker tailscale)
selected=()
plugin_directory() {
  if [[ $1 == snapmaker ]]; then
    printf '%s\n' "$repo/extensions/snapmaker"
  else
    printf '%s\n' "$source/$1"
  fi
}
test -f "$project/project.godot"
case "$selection" in
  none) ;;
  all)
    for name in "${known[@]}"; do
      plugin_source=$(plugin_directory "$name")
      if [[ -f "$plugin_source/manifest.json" || -f "$plugin_source/$name.zip" ]]; then selected+=("$name"); fi
    done
    ;;
  *)
    IFS=, read -r -a selected <<<"$selection"
    for name in "${selected[@]}"; do
      case "$name" in christmas|office|moon|snapmaker|tailscale) ;; *) echo "Unknown external plugin: $name" >&2; exit 2;; esac
    done
    ;;
esac
# Trusted local extensions use `local.<name>` IDs. Core-only builds skip them, and QA
# builds include them only when NOOKEN_LOCAL_PLUGINS names the folder explicitly.
local_source=${NOOKEN_LOCAL_PLUGINS:-${XDG_DATA_HOME:-$HOME/.local/share}/nooken/extensions}
local_names=()
if [[ "$selection" != none && ( "$qa" != 1 || -n "${NOOKEN_LOCAL_PLUGINS:-}" ) && -d "$local_source" ]]; then
  for folder in "$local_source"/*/; do
    [[ -d "$folder" ]] || continue
    name=$(basename -- "$folder")
    [[ "$name" =~ ^[a-z][a-z0-9_]*$ && ! -L "${folder%/}" ]] || { echo "Skipping local extension folder: $name" >&2; continue; }
    [[ " phone ${known[*]} " != *" $name "* ]] || { echo "Local extension $name uses a first-party name" >&2; exit 2; }
    if [[ -f "$folder/manifest.json" && -f "$folder/godot/plugin.gd" ]]; then
      if python3 "$repo/scripts/launch/plugin_versions.py" "$project/project.godot" "$folder/manifest.json" "local.$name"; then
        local_names+=("$name")
      else
        echo "Skipping incompatible local extension: $name" >&2
      fi
    fi
  done
fi
for name in "${selected[@]}"; do
  plugin_source=$(plugin_directory "$name")
  if [[ -f "$plugin_source/$name.zip" ]]; then continue; fi
  test -f "$plugin_source/godot/plugin.gd" && test -f "$plugin_source/manifest.json" || {
    echo "Missing plugin source at $plugin_source" >&2
    exit 2
  }
  python3 "$repo/scripts/launch/plugin_versions.py" "$project/project.godot" "$plugin_source/manifest.json" "nooken.$name"
done

external="$project/plugins/external"
[[ ! -L "$external" && ! -L "$project/qa" ]] || { echo "Unexpected link in $project" >&2; exit 1; }
mkdir -p "$external"
changed=0
for name in "${known[@]}"; do
  [[ ! -L "$external/$name" ]] || { echo "Unexpected plugin link: $name" >&2; exit 1; }
  if [[ " ${selected[*]} " == *" $name "* ]]; then
    plugin_source=$(plugin_directory "$name")
    mkdir -p "$external/$name"
    if [[ -f "$plugin_source/$name.zip" ]]; then
      changes=$(rsync -ti "$plugin_source/$name.zip" "$external/$name/package.zip")
      if [[ -f "$external/$name/plugin.gd" ]]; then
        find "$external/$name" -mindepth 1 -maxdepth 1 ! -name package.zip -exec rm -rf -- {} +
        changed=1
      fi
    else
      changes=$(rsync -rti --delete "$plugin_source/godot/" "$plugin_source/manifest.json" "$external/$name/")
    fi
    if [[ -n "$changes" ]]; then changed=1; fi
  else
    rm -rf -- "$external/$name"
  fi
done
for name in "${local_names[@]}"; do
  [[ ! -L "$external/$name" ]] || { echo "Unexpected plugin link: $name" >&2; exit 1; }
  mkdir -p "$external/$name"
  changes=$(rsync -rti --delete "$local_source/$name/godot/" "$local_source/$name/manifest.json" "$external/$name/")
  if [[ -n "$changes" ]]; then changed=1; fi
done
for folder in "$external"/*/; do
  [[ -d "$folder" ]] || continue
  name=$(basename -- "$folder")
  if [[ " ${known[*]} ${local_names[*]} " != *" $name "* ]]; then rm -rf -- "${folder%/}"; changed=1; fi
done
if [[ "$qa" == 1 ]]; then
  mkdir -p "$project/qa"
  rsync -rt --delete "$repo/tests/game/" "$project/qa/"
else
  rm -rf -- "$project/qa"
fi

# A removed overlay has no source timestamp for the import check to notice.
stamp="$project/.nooken-extras"
signature="$qa:${selected[*]}:${local_names[*]}"
if [[ "$changed" == 1 || ! -f "$stamp" || "$(cat "$stamp")" != "$signature" ]]; then
  printf '%s\n' "$signature" > "$stamp"
fi
