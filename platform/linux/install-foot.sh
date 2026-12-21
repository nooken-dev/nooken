#!/usr/bin/env bash
# Optional, per-user OpenCode terminal for Ubuntu 24.04. Keep the distro's
# terminal, shell defaults, PATH, and program library search paths unchanged.
set -euo pipefail
umask 077
unset CDPATH
. /etc/os-release
[[ $EUID -ne 0 && $ID == ubuntu && $VERSION_ID == 24.04 && $(uname -m) == x86_64 &&
   $HOME == /* && $HOME != / ]] || {
  echo 'Run as the game user on Ubuntu 24.04 x86-64.' >&2
  exit 1
}
base="$HOME/.local/opt/puffin/foot"
mkdir -p "$base"
[[ ! -L $base ]]
exec 9<"$base"
flock -n 9
if [[ -e "$base/launch" || -L "$base/launch" ]]; then
  [[ $(readlink "$base/launch") =~ ^[a-f0-9]{24}/launch$ ]] || {
    echo "Preserving an unrelated launcher at $base/launch" >&2
    exit 1
  }
fi
work=$(mktemp -d "$base/build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
cd "$work"
# apt verifies the package digests from the signed local Ubuntu indexes.
apt-get -o APT::Get::AllowUnauthenticated=false download foot libfcft4t64 libutf8proc3
for pkg in foot libfcft4t64 libutf8proc3; do
  archive=("${pkg}_"*.deb)
  [[ ${#archive[@]} == 1 && $(dpkg-deb -f "${archive[0]}" Package) == "$pkg" ]]
  sha256sum "${archive[0]}" >> packages
  dpkg-deb -x "${archive[0]}" release
done
cat >release/launch <<'FOOT'
#!/bin/bash -p
set -eu
root=$(dirname "$(readlink -f "$0")")/usr
# Only the terminal needs these libraries. Its PTY child inherits no paths.
exec /lib64/ld-linux-x86-64.so.2 --library-path "$root/lib/x86_64-linux-gnu" \
  "$root/bin/foot" --config=/dev/null --term=xterm-256color -o workers=2 \
  -o 'font=monospace:size=12' -o 'pad=4x4 center' "$@"
FOOT
chmod 700 release/launch
revision=$(cat packages release/launch | sha256sum | cut -c1-24)
if [[ ! -e "$base/$revision" ]]; then mv -T release "$base/$revision"; fi
"$base/$revision/launch" --version
ln -s "$revision/launch" next
mv -Tf -- next "$base/launch"
echo "Puffin Bay will use Foot for newly launched OpenCode sessions."
