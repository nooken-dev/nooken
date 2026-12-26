#!/usr/bin/env bash
# Smithay normally binds a filesystem socket and owns the Xwayland child.
# WSLg's /tmp/.X11-unix is read-only. Landside reserves an abstract socket,
# launches on the first connection, and reaps the child before returning.
set -euo pipefail
cd "$(dirname "$0")"
revision=907cdaa774f9d7d62a2767a4de98bd4c6780df12
digest=350e2636f6b4fb6bf782a9331083fcd26b68fadd195741debd45b34aad2540cf
patches=(smithay-external-client.patch smithay-clipboard.patch smithay-shm.patch)
cache="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/smithay"
patch_digest=$(sha256sum "${patches[@]}" | sha256sum | cut -d' ' -f1)
source_dir="$cache/$revision-$patch_digest"
mkdir -p "$cache" target
exec 9>"$cache/build.lock"
flock 9
if [[ ! -f "$source_dir/Cargo.toml" ]]; then
    archive="$cache/$revision.tar.gz"
    scratch=$(mktemp -d "$cache/staging.XXXXXXXX")
    trap 'rm -rf -- "$scratch"' EXIT
    if [[ ! -f $archive ]]; then
        curl --fail --silent --show-error --location --retry 3 \
            "https://codeload.github.com/Smithay/smithay/tar.gz/$revision" -o "$scratch/source.tar.gz"
        printf '%s  %s\n' "$digest" "$scratch/source.tar.gz" | sha256sum --check --status
        mv "$scratch/source.tar.gz" "$archive"
    fi
    printf '%s  %s\n' "$digest" "$archive" | sha256sum --check --status
    mkdir "$scratch/source"
    tar -xzf "$archive" --strip-components=1 -C "$scratch/source"
    for patch_file in "${patches[@]}"; do
        patch --batch --fuzz=0 -p1 -d "$scratch/source" < "$patch_file"
    done
    mv "$scratch/source" "$source_dir"
fi
if [[ ! target/smithay -ef "$source_dir" ]]; then
    ln -sfnT "$source_dir" target/smithay
fi
