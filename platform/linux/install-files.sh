#!/usr/bin/env bash
# Install a private GNOME Files runtime for Nooken on Ubuntu 24.04.
# Only the signed archive indexes and explicitly selected package data are used.
set -euo pipefail
umask 077
export LC_ALL=C
unset CDPATH

fail() { echo "$*" >&2; exit 1; }
. /etc/os-release
[[ $EUID -ne 0 && $(uname -sm) == 'Linux x86_64' && $ID == ubuntu && $VERSION_ID == 24.04 ]] ||
  fail 'Run as the regular game user on Ubuntu 24.04 x86-64.'
[[ $HOME == /* && $HOME != / ]] || fail 'Use an absolute home directory.'
for tool in apt-get apt-cache curl dbus-run-session dpkg-deb flock glib-compile-schemas gpgv python3 sha256sum tar; do
  command -v "$tool" >/dev/null || fail "Missing $tool."
done
/usr/bin/python3 -I -B -c 'from gi.repository import Gio, GLib' || fail 'Install python3-gi and gir1.2-glib-2.0 first.'
[[ -r /usr/share/keyrings/ubuntu-archive-keyring.gpg ]] || fail 'Install ubuntu-keyring first.'
if [[ -n ${NOOKEN_FILES_ARCHIVES:-} ]]; then
  [[ $NOOKEN_FILES_ARCHIVES == /* && -d $NOOKEN_FILES_ARCHIVES ]] ||
    fail 'Set NOOKEN_FILES_ARCHIVES to an absolute directory of Ubuntu archives.'
fi

assets=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/files
base="$HOME/.local/opt/puffin-files"
bin="$HOME/.local/bin"
launcher="$bin/puffin-nautilus"
[[ ! -L $base ]] || fail "Preserving unrelated link $base."
mkdir -p "$base" "$bin"
exec 9<"$base"
flock -n 9 || fail 'Another Files installation is running.'
previous=
if [[ -e $launcher || -L $launcher ]]; then
  previous=$(readlink "$launcher") || fail "Preserving unrelated launcher $launcher."
  old=$(dirname "$previous")
  [[ $previous == "$old/nautilus" && $(dirname "$old") == "$base" &&
     ${old##*/} =~ ^resolute-[0-9a-f]{24}$ && ! -L $old && -f $old/.puffin-sha256 &&
     -f $previous && ! -L $previous ]] && grep -Eq '^# (Nooken|Landside) private Wayland Files$' "$previous" ||
    fail "Preserving unrelated launcher $launcher."
fi

work=$(mktemp -d "$base/.install.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
cd "$work"
/usr/bin/python3 -I -B "$assets/archives.py" resolve
install -m 0755 "$assets/nautilus" nautilus
install -m 0644 "$assets/session.conf" session.conf
# Include the entire package set and both launch files in the release ID.
# A library-only security update must also get a fresh, immutable directory.
release=$(sha256sum .puffin-sha256 nautilus session.conf | sha256sum)
target="$base/resolute-${release:0:24}"
if [[ -e $target || -L $target ]]; then
  [[ -d $target && ! -L $target ]] || fail "Unexpected installation at $target."
  for file in .puffin-sha256 nautilus session.conf; do
    [[ -f $target/$file && ! -L $target/$file ]] && cmp -s "$file" "$target/$file" ||
      fail "Preserving unexpected installation at $target."
  done
  check="$target"
else
  /usr/bin/python3 -I -B "$assets/archives.py" fetch
  mkdir runtime
  for archive in archives/*.deb; do
    # Read only the payload. Never run a package script or register desktop,
    # D-Bus, systemd or autostart entries in the host session.
    dpkg-deb --fsys-tarfile "$archive" |
      tar -xf - --no-same-owner --no-same-permissions -C runtime \
        --exclude='./usr/share/applications' --exclude='./usr/share/dbus-1' \
        --exclude='./usr/lib/systemd' ./usr
  done
  glib-compile-schemas --strict runtime/usr/share/glib-2.0/schemas
  mv .puffin-sha256 nautilus session.conf runtime/
  check="$work/runtime"
fi

# Verify compatibility with the Noble base image before replacing any link.
[[ -x $check/usr/bin/nautilus && -s $check/usr/share/glib-2.0/schemas/gschemas.compiled ]] ||
  fail 'The extracted Files runtime is incomplete.'
lib="$check/usr/lib/x86_64-linux-gnu"
env -i "$lib/ld-linux-x86-64.so.2" --library-path "$lib:$lib/libunity" \
  --list "$check/usr/bin/nautilus" >/dev/null
version=$("$check/nautilus" --version)
if [[ $check != "$target" ]]; then mv -T -- "$check" "$target"; fi
if [[ ! $previous ]]; then
  ln -sT -- "$target/nautilus" "$launcher"
elif [[ $previous != "$target/nautilus" ]]; then
  [[ $(readlink "$launcher") == "$previous" ]] || fail "The launcher changed during installation."
  ln -s -- "$target/nautilus" "$work/link"
  mv -T -- "$work/link" "$launcher"
fi
printf 'Nooken Files (%s) installed at %s\n' "$version" "$launcher"
