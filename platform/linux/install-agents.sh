#!/usr/bin/env bash
# Native, user-local programs for the developer desk. No accounts or
# instructions from the host are transferred by this installer.
set -euo pipefail
umask 077
[[ $(uname -sm) == "Linux x86_64" && $EUID != 0 ]] || exit 2
cache="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/clis"
bin="$HOME/.local/bin"
root="$HOME/.local/opt/puffin"
mkdir -p "$cache" "$bin" "$root"
stage=$(mktemp -d "$root/.tools.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
install_archive() {
    local name=$1 file="$cache/$2" hash=$3 url=$4 strip=$5
    if [[ -d "$root/$name" && -f "$root/$name/.sha" && $(<"$root/$name/.sha") == "$hash" ]]; then return; fi
    if [[ -e "$root/$name" ]]; then echo "Check existing $root/$name." >&2; exit 1; fi
    if [[ ! -s "$file" ]]; then
        curl -qfsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --retry 3 "$url" -o "$stage/$2"
        printf '%s  %s\n' "$hash" "$stage/$2" | sha256sum --check -
        mv -T -- "$stage/$2" "$file"
    fi
    printf '%s  %s\n' "$hash" "$file" | sha256sum --check -
    mkdir "$stage/$name"
    tar --no-same-owner --no-same-permissions --strip-components="$strip" -xf "$file" -C "$stage/$name"
    echo "$hash" > "$stage/$name/.sha"
    mv -T "$stage/$name" "$root/$name"
}
link_tool() {
    local link="$bin/$1" target="$root/$2"
    [[ -x "$target" ]] || { echo "Missing $target" >&2; exit 1; }
    if [[ -e "$link" || -L "$link" ]]; then
        if [[ $(readlink "$link" || true) != "$target" ]]; then
            echo "Preserving existing $link." >&2
        fi
    else
        ln -s "$target" "$link"
    fi
}
install_archive node-26.15.0 node-26.15.0.tar.xz \
    8cca2e7a67e8e7d21ba7929638b18c5ad1c77a3229c1105b687dd1522b7c3fc6 \
    https://nodejs.org/dist/v26.15.0/node-v26.15.0-linux-x64.tar.xz 1
install_archive codex-0.177.4 codex-0.177.4.tgz \
    59e1a39c26fefa79dc757aaaa0bdcb5416d68b0cb27f0f810b63f653c3709182 \
    https://registry.npmjs.org/@openai/codex/-/codex-0.177.4-linux-x64.tgz 3
install_archive opencode-2.5.1 opencode-2.5.1.tgz \
    44fb9fb3de611c98ea42a1f5b5fc016952044f69afafd392b86f867b64291def \
    https://github.com/anomalyco/opencode/releases/download/v2.5.1/opencode-linux-x64.tar.gz 0
for command in node npm npx; do link_tool "$command" "node-26.15.0/bin/$command"; done
link_tool codex codex-0.177.4/bin/codex
link_tool opencode opencode-2.5.1/opencode
export PATH="$bin:$PATH"
node --version
codex --version
opencode --version
