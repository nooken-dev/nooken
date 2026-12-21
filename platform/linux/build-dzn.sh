#!/usr/bin/env bash
# Optional, user-local Mesa Dozen for WSLg on Ubuntu 24.04 x86_64.
# Requires build-essential pkg-config patch python3-venv python3-packaging python3-yaml
# python3-mako python3-ply ninja-build flex bison libelf-dev libzstd-dev
# libexpat1-dev libudev-dev libwayland-dev libwayland-bin libdrm-dev
# libdisplay-info-dev zlib1g-dev vulkan-tools curl ca-certificates xz-utils
# Mesa explicitly marks this implementation non-conformant and experimental.
set -euo pipefail
if [[ ! -e /dev/dxg || ! -d /mnt/wslg || "$(uname -m)" != x86_64 ]]; then
    echo "This optional Vulkan path requires x86_64 WSLg with GPU access." >&2
    exit 1
fi
patch_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# PUFFIN_DZN_FAST_PRESENT=1 opts into the large-frame SHM copy at run time.
patches=("$patch_dir/dzn-wsl-nvidia.patch" "$patch_dir/dzn-wsl-uploads.patch"
         "$patch_dir/dzn-wsl-present.patch")
if [[ ${PUFFIN_DZN_UNREAL:-} == 1 ]]; then
    patches+=("$patch_dir/dzn-wsl-unreal.patch")
fi
revision=$(cat "${patches[@]}" | sha256sum | cut -d' ' -f1)
root="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/dzn"
mkdir -p "$root"
cd "$root"
exec 8>build.lock
flock -n 8 || { echo "Already building Dozen." >&2; exit 1; }
prefix="$PWD/local"
icd="$prefix/share/vulkan/icd.d/dzn_icd.x86_64.json"
probe() {
    VK_DRIVER_FILES="$icd" vulkaninfo --summary
    printf '\nTo select Dozen for a single command, prefix it with\nVK_DRIVER_FILES=%q\n' "$icd"
}
if [[ -s "$icd" && -s "$prefix/lib/libvulkan_dzn.so" &&
      -f "$prefix/.puffin-revision" && $(<"$prefix/.puffin-revision") == "$revision" ]]; then
    probe
    exit 0
fi

# The Mesa 26.3.2 tarball was verified against its detached signature from
# Dylan Baker, 71C4B75620BC75708B4BDB254C95FAAB3EB073EC. Protocols 1.49
# uses the SHA-256 pinned in Mesa's subprojects/wayland-protocols.wrap.
fetch() {
    local file=$1 hash=$2 url=$3
    if [[ ! -s "$file" ]]; then
        curl -fSL --retry 3 --connect-timeout 20 --proto '=https' --proto-redir '=https' "$url" -o "$file.part"
        printf '%s  %s\n' "$hash" "$file.part" | sha256sum -c -
        mv "$file.part" "$file"
    fi
    printf '%s  %s\n' "$hash" "$file" | sha256sum -c -
    tar -xf "$file"
}
fetch mesa-26.3.2.tar.xz \
    a517285df253e605b5f5cb3ed600c2b2d44540e32ce46aa118d244bec89b103d \
    https://archive.mesa3d.org/mesa-26.3.2.tar.xz
fetch directx-1.619.1.tar.gz \
    6193774904c940eebb9b0c51b816b93dd776cfeb25a951f0f4a58f22387e5008 \
    https://codeload.github.com/microsoft/DirectX-Headers/tar.gz/refs/tags/v1.619.1
fetch wayland-protocols-1.49.tar.xz \
    ec4c8f74942d6dff7ace8b4ce4764f0ef9ff618a935d974ea77edee2ad240b14 \
    https://gitlab.freedesktop.org/wayland/wayland-protocols/-/releases/1.49/downloads/wayland-protocols-1.49.tar.xz

# Without this change, small texture uploads can be transparent on NVIDIA
# under WSLg, including the white texture behind every Godot style box.
# Also reuse upload memory on idle command buffers. This avoids writing
# 17.28 MB of zeros per High frame on the 1600 x 960 test walk.
for fix in "${patches[@]}"; do
    patch --batch --forward -p1 -d mesa-26.3.2 < "$fix"
done
python3 -m venv --system-site-packages .venv
source .venv/bin/activate
python3 -m pip install --disable-pip-version-check --no-deps --only-binary=:all: --require-hashes -r /dev/stdin <<'REQ'
meson==1.9.1 --hash=sha256:f824ab770c041a202f532f69e114c971918ed2daff7ea56583d80642564598d0
REQ
common=(--prefix "$prefix" --libdir lib --buildtype=release --wrap-mode=nodownload)
meson setup dx-build DirectX-Headers-1.619.1 "${common[@]}" -Dbuild-test=false
meson install -C dx-build
meson setup protocols-build wayland-protocols-1.49 "${common[@]}" -Dtests=false
meson install -C protocols-build
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig:$prefix/share/pkgconfig"
meson setup build mesa-26.3.2 "${common[@]}" \
    -Dgallium-drivers= -Dvulkan-drivers=microsoft-experimental -Dplatforms=wayland \
    -Dopengl=false -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled \
    -Dshared-glapi=disabled -Dgles1=disabled -Dgles2=disabled -Dbuild-tests=false \
    -Dlibunwind=disabled -Dvideo-codecs= -Dvulkan-layers=
ninja -C build -j"${JOBS:-$(nproc)}"
meson install -C build --no-rebuild
probe
printf '%s\n' "$revision" > "$prefix/.puffin-revision"
