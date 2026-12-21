#!/bin/bash
# Build an Apple Silicon or universal preview in an isolated export directory.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ $(uname -sm) == "Darwin arm64" ]] || { echo "Build on an Apple Silicon Mac."; exit 1; }
godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
out=${1:-"$PWD/dist/Puffin Bay Preview.app"}
[[ $out = /*.app && ! -e $out ]] || { echo "Choose an unused absolute .app path."; exit 1; }
mkdir -p "$(dirname "$out")"
stage=$(mktemp -d "${TMPDIR:-/tmp}/puffin-mac.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
arch=${PUFFIN_MAC_ARCH:-arm64}
[[ $arch == arm64 || $arch == universal ]] || { echo "Choose arm64 or universal."; exit 1; }
export MACOSX_DEPLOYMENT_TARGET=14.0
build_bridge() {
    local cpu=$1 src obj framework
    local args=()
    for src in platform/macos/*.m; do
        obj="$stage/$cpu-$(basename "$src" .m).o"
        xcrun clang -arch "$cpu" -O3 -fobjc-arc -fblocks -Wall -Wextra -c "$src" -o "$obj"
        args+=(-C "link-arg=$obj")
    done
    for framework in Cocoa ScreenCaptureKit CoreVideo CoreMedia Accelerate ApplicationServices QuartzCore; do
        args+=(-C link-arg=-framework -C "link-arg=$framework")
    done
    shift
    cargo rustc --locked --manifest-path platform/linux/bridge/Cargo.toml --lib --release "$@" -- "${args[@]}"
}
build_bridge arm64
mkdir -p "$stage/island/bin"
rsync -a --exclude=/.godot --exclude=/bin --exclude=/qa --exclude=/plugins/external \
    --exclude=/game.local.toml --exclude='/config.d/*.local.toml' --exclude=/export_credentials.cfg game/ "$stage/island/"
bash scripts/stage-extras.sh "$stage/island" "${PUFFIN_EXTERNAL_PLUGINS:-none}" 0
target=${CARGO_TARGET_DIR:-platform/linux/bridge/target}
bridge=libgameos_bridge.dylib
if [[ $arch == universal ]]; then
    build_bridge x86_64 --target x86_64-apple-darwin
    xcrun lipo -create "$target/release/$bridge" "$target/x86_64-apple-darwin/release/$bridge" \
        -output "$stage/island/bin/$bridge"
else
    cp "$target/release/$bridge" "$stage/island/bin/"
fi
sed "s|^binary_format/architecture=.*|binary_format/architecture=\"$arch\"|" \
    platform/macos/export_presets.cfg > "$stage/island/export_presets.cfg"
sed -i '' -e 's|^config/name=.*|config/name="Puffin Bay Preview"|' \
    -e 's|^config/custom_user_dir_name=.*|config/custom_user_dir_name="Puffin Bay Preview"|' \
    -e '/^\[rendering\]/a\
textures/vram_compression/import_etc2_astc=true
' "$stage/island/project.godot"
"$godot" --headless --path "$stage/island" --import
"$godot" --headless --path "$stage/island" --export-release "Mac Preview" "$out"
codesign --verify --deep --strict "$out"
if [[ $arch == universal ]]; then
    for binary in "$out"/Contents/MacOS/* "$out/Contents/Frameworks/$bridge"; do
        xcrun lipo "$binary" -verify_arch arm64 x86_64
    done
fi
echo "Exported $out"
