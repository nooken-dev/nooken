#!/usr/bin/env bash
# Install the official x86-64 Linux desktop from the pinned Nightly release.
# https://github.com/pingdotgg/t3code/releases/tag/v0.1.17-nightly.20261215.6275
# No root, package scripts, system links, or setuid helper are required.
set -euo pipefail
umask 077

version=0.1.17-nightly.20261215.6275
sha256=30e3a667cc0477272d23aba0ed609a7eb6815f6e0d76d980566f7fa0912931ba
name="T3-Code-$version-amd64.deb"
url="https://github.com/pingdotgg/t3code/releases/download/v$version/$name"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/t3-code"
root="$HOME/.local/opt/puffin"
app="$root/t3-$version"
bin="$HOME/.local/bin"
launcher="$bin/puffin-t3"

if [[ $(uname -sm) != 'Linux x86_64' || $EUID == 0 ]]; then
    echo 'Run as your regular user on x86-64 Linux.' >&2
    exit 1
fi
for tool in curl dpkg-deb sha256sum tar xdg-open; do
    if ! command -v "$tool" >/dev/null; then
        echo "Missing $tool. Install curl, dpkg, tar and xdg-utils first." >&2
        exit 1
    fi
done
if [[ -e $launcher || -L $launcher ]]; then
    if [[ ! -L $launcher || $(readlink "$launcher") != "$root"/t3-*/launch ]]; then
        echo "Preserving unrelated launcher $launcher" >&2
        exit 1
    fi
fi

mkdir -p "$root" "$bin" "$cache"
stage=$(mktemp -d "$root/.t3-stage.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
verify() {
    printf '%s  %s\n' "$sha256" "$1" | sha256sum --check --status
}
if [[ ! -e $app ]]; then
    if [[ ! -f $cache/$name ]] || ! verify "$cache/$name"; then
        echo "Fetching T3 Code $version for Linux…"
        curl -q --fail --show-error --location --retry 3 --connect-timeout 20 \
            --proto '=https' --proto-redir '=https' -o "$stage/$name" "$url"
        if ! verify "$stage/$name"; then
            echo 'The T3 Code release checksum did not match.' >&2
            exit 1
        fi
        mv -T -- "$stage/$name" "$cache/$name"
    fi
    # Extract only the application tree, leaving desktop entries and privileged helpers out.
    mkdir "$stage/app"
    dpkg-deb --fsys-tarfile "$cache/$name" |
        tar -xf - --no-same-owner --no-same-permissions --exclude='*/chrome-sandbox' \
            --strip-components=3 -C "$stage/app" './opt/T3 Code (Nightly)'
    if [[ ! -x $stage/app/t3code || -n $(find "$stage/app" -type f -perm /6000 -print -quit) ]]; then
        echo 'The extracted desktop files are invalid.' >&2
        exit 1
    fi
    printf '%s\n' "$sha256" > "$stage/app/.puffin-sha256"
    mv -T -- "$stage/app" "$app"
fi
if [[ ! -x $app/t3code || ! -f $app/.puffin-sha256 || $(<"$app/.puffin-sha256") != "$sha256" ]]; then
    echo "Unexpected installation at $app" >&2
    exit 1
fi
if ldd "$app/t3code" | grep 'not found'; then
    echo 'Install the missing shared libraries before launching T3 Code.' >&2
    exit 1
fi
cat > "$stage/launch" <<'LAUNCH'
#!/usr/bin/env bash
set -eu
here=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
: "${WAYLAND_DISPLAY:?Open T3 Code in a Wayland session}"
export PATH="$HOME/.local/bin:$PATH" GDK_BACKEND=wayland
unset DISPLAY ELECTRON_RUN_AS_NODE
# Chromium submits software-rasterized SHM buffers to the private display.
# Its normal unprivileged user namespace sandbox stays enabled.
exec "$here/t3code" --ozone-platform=wayland --disable-gpu "$@"
LAUNCH
chmod 755 "$stage/launch"
mv -T -- "$stage/launch" "$app/launch"
ln -s "$app/launch" "$stage/link"
mv -T -- "$stage/link" "$launcher"
printf 'Installed T3 Code %s at %s\n' "$version" "$launcher"
