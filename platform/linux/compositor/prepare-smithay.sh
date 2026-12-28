#!/usr/bin/env bash
# Smithay normally binds a filesystem socket and owns the Xwayland child.
# WSLg's /tmp/.X11-unix is read-only. Nooken reserves an abstract socket,
# launches on the first connection, and reaps the child before returning.
set -euo pipefail
cd "$(dirname "$0")"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/nooken/smithay"
mkdir -p "$cache" target
exec 9>"$cache/build.lock"
flock 9

# Publish immutable sources only after verifying the archive and applying
# every patch. Concurrent feature builds may use the same cached tree.
prepare_source() (
    local name="$1" revision="$2" digest="$3" url="$4"
    shift 4
    local source_dir archive scratch patch_file patch_digest
    patch_digest=$(sha256sum "$@" | sha256sum | cut -d' ' -f1)
    source_dir="$cache/$revision-$patch_digest"
    if [[ ! -f "$source_dir/Cargo.toml" ]]; then
        archive="$cache/$revision.tar.gz"
        scratch=$(mktemp -d "$cache/staging.XXXXXXXX")
        trap 'rm -rf -- "$scratch"' EXIT
        if [[ ! -f $archive ]]; then
            curl --fail --silent --show-error --location --retry 3 --retry-all-errors --connect-timeout 20 "$url" -o "$scratch/source.tar.gz"
            printf '%s  %s\n' "$digest" "$scratch/source.tar.gz" | sha256sum --check --status
            mv "$scratch/source.tar.gz" "$archive"
        fi
        printf '%s  %s\n' "$digest" "$archive" | sha256sum --check --status
        mkdir "$scratch/source"
        tar -xzf "$archive" --strip-components=1 -C "$scratch/source"
        for patch_file in "$@"; do
            patch --batch --fuzz=0 -p1 -d "$scratch/source" < "$patch_file"
        done
        mv "$scratch/source" "$source_dir"
    fi
    if [[ ! target/$name -ef "$source_dir" ]]; then
        ln -sfnT "$source_dir" "target/$name"
    fi
)

revision=907cdaa774f9d7d62a2767a4de98bd4c6780df12
prepare_source smithay "$revision" 350e2636f6b4fb6bf782a9331083fcd26b68fadd195741debd45b34aad2540cf \
    "https://codeload.github.com/Smithay/smithay/tar.gz/$revision" \
    smithay-external-client.patch smithay-clipboard.patch smithay-shm.patch

# Godot can terminate on SIGPIPE. Suppress it only on sends to Xwayland.
prepare_source x11rb x11rb-0.14.0 5a8885a854a8bfdf87a301e53e41b17c5f8f33639903131338b997b1eb614f44 \
    https://static.crates.io/crates/x11rb/x11rb-0.14.0.crate x11rb-nosignal.patch
