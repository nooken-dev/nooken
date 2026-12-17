#!/bin/bash
# Build a local arm64 preview without importing assets in the shared checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -sm) == "Darwin arm64" ]] || { echo "Build on an Apple Silicon Mac."; exit 1; }
godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
out=${1:-"$PWD/dist/Puffin Bay Preview.app"}
[[ $out = /*.app && ! -e $out ]] || { echo "Choose an unused absolute .app path."; exit 1; }
mkdir -p "$(dirname "$out")"
stage=$(mktemp -d "${TMPDIR:-/tmp}/puffin-mac.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
args=()
for src in macos/*.m; do
    obj="$stage/$(basename "$src" .m).o"
    xcrun clang -O3 -fobjc-arc -fblocks -mmacosx-version-min=14.0 -Wall -Wextra -c "$src" -o "$obj"
    args+=(-C "link-arg=$obj")
done
for framework in Cocoa ScreenCaptureKit CoreVideo CoreMedia Accelerate ApplicationServices QuartzCore; do
    args+=(-C link-arg=-framework -C "link-arg=$framework")
done
cargo rustc --locked --manifest-path linux/bridge/Cargo.toml --lib --release -- "${args[@]}"
mkdir -p "$stage/island/bin"
rsync -a --exclude=/.godot --exclude=/bin island/ "$stage/island/"
cp "${CARGO_TARGET_DIR:-linux/bridge/target}/release/libgameos_bridge.dylib" "$stage/island/bin/"
cp macos/export_presets.cfg "$stage/island/"
sed -i '' -e 's|^config/name=.*|config/name="Puffin Bay Preview"|' \
    -e 's|^config/custom_user_dir_name=.*|config/custom_user_dir_name="Puffin Bay Preview"|' \
    -e '/^\[rendering\]/a\
textures/vram_compression/import_etc2_astc=true
' "$stage/island/project.godot"
"$godot" --headless --path "$stage/island" --import
"$godot" --headless --path "$stage/island" --export-release "Mac Preview" "$out"
codesign --verify --deep --strict "$out"
echo "Exported $out"
