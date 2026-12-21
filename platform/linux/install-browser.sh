#!/usr/bin/env bash
# Install Mozilla's Linux Firefox build for the island only. No system packages,
# default browser settings, account data or existing browser profiles are used.
set -euo pipefail
umask 077
[[ $(uname -sm) == 'Linux x86_64' && $EUID -ne 0 ]] || {
  echo 'Run as the regular game user on x86-64 Linux.' >&2
  exit 1
}
for dep in curl gpg gpgv python3 sha512sum tar xz; do
  command -v "$dep" >/dev/null || { echo "Missing $dep." >&2; exit 1; }
done
fetch() {
  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --location \
    --retry 3 --connect-timeout 15 --max-time 450 "$1" -o "$2"
}

base="$HOME/.local/opt/puffin-firefox"
bin="$HOME/.local/bin"
mkdir -p "$base" "$bin"
work=$(mktemp -d "$base/.download.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
launcher="$bin/puffin-firefox"
if [[ -L "$launcher" || ( -e "$launcher" && ! -f "$launcher" ) ]] ||
    { [[ -f "$launcher" ]] && ! grep -q '^# Puffin Bay private Wayland Firefox$' "$launcher"; }; then
  echo "An unrelated file already exists at $launcher." >&2
  exit 1
fi

version=${1:-}
if [[ -z $version ]]; then
  fetch https://product-details.mozilla.org/1.0/firefox_versions.json "$work/versions.json"
  version=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["LATEST_FIREFOX_VERSION"])' "$work/versions.json")
fi
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || { echo 'Expected a Firefox release version.' >&2; exit 1; }
release="https://archive.mozilla.org/pub/firefox/releases/$version"
file="linux-x86_64/en-US/firefox-$version.tar.xz"
target="$base/$version"
if [[ ! -x "$target/firefox" || ! -f "$target/.puffin-sha512" ]]; then
  [[ ! -e $target && ! -L $target ]] || { echo "Unexpected existing directory $target." >&2; exit 1; }
  for name in KEY SHA512SUMS SHA512SUMS.asc; do
    fetch "$release/$name" "$work/$name"
  done
  # Pin Mozilla's primary release key, including signatures by its subkeys.
  # https://support.mozilla.org/en-US/kb/install-firefox-linux
  signer=14F26682D0916CDD81E37B6D61B7B526D98F0353
  (
    cd "$work"
    export GNUPGHOME="$work"
    gpg --batch --no-options --dearmor -o mozilla.gpg KEY
    gpgv --keyring "$work/mozilla.gpg" --status-fd 1 SHA512SUMS.asc SHA512SUMS > signature
    awk -v key="$signer" '$2=="VALIDSIG" && $NF==key { ok=1 } END { exit !ok }' signature
    sha=$(awk -v file="$file" '$2==file { print $1 }' SHA512SUMS)
    [[ $sha =~ ^[0-9a-f]{128}$ ]] || { echo 'Could not identify the archive checksum.' >&2; exit 1; }
    if [[ -n ${PUFFIN_FIREFOX_ARCHIVE:-} ]]; then
      [[ $PUFFIN_FIREFOX_ARCHIVE == /* ]] || { echo 'Use an absolute archive path.' >&2; exit 1; }
      cp -- "$PUFFIN_FIREFOX_ARCHIVE" firefox.tar.xz
    else
      fetch "$release/$file" firefox.tar.xz
    fi
    printf '%s  firefox.tar.xz\n' "$sha" | sha512sum --check -
    tar -xJf firefox.tar.xz --no-same-owner
    test -x firefox/firefox
    printf '%s\n' "$sha" > firefox/.puffin-sha512
    mv -T firefox "$target"
  )
fi

cat > "$work/launcher" <<'LAUNCH'
#!/usr/bin/env bash
# Puffin Bay private Wayland Firefox
set -euo pipefail
umask 077
[[ ${WAYLAND_DISPLAY:-} == /*/puffin-??????/wayland && -S $WAYLAND_DISPLAY && -O $WAYLAND_DISPLAY ]] || {
  echo 'Open Firefox on an island monitor.' >&2
  exit 1
}
profile=${PUFFIN_FIREFOX_PROFILE:-${XDG_DATA_HOME:-$HOME/.local/share}/puffin-bay/firefox/default}
[[ $profile == /* ]] || { echo 'Firefox requires an absolute profile directory.' >&2; exit 1; }
if [[ ! -e $profile ]]; then
  mkdir -p "$profile"
  # Initial preferences only. Firefox owns these settings after the first run.
  ( set -C; cat > "$profile/prefs.js" <<'PREFS'
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
PREFS
  )
fi
unset DISPLAY WAYLAND_SOCKET
export MOZ_ENABLE_WAYLAND=1 GDK_BACKEND=wayland
exec "$HOME/.local/opt/puffin-firefox/@version@/firefox" -no-remote -new-instance -profile "$profile" "$@"
LAUNCH
sed -i "s/@version@/$version/" "$work/launcher"
chmod 755 "$work/launcher"
# The private browser has no system desktop entry. Expose just its icon at
# a stable path so the headset doesn't have to guess the installed version.
icon=browser/chrome/icons/default/default128.png
if [[ -f "$target/$icon" && ( ! -e "$base/icon.png" || -L "$base/icon.png" ) ]]; then
  ln -s "$version/$icon" "$work/icon.png"
  mv -T "$work/icon.png" "$base/icon.png"
fi
mv -T "$work/launcher" "$launcher"
printf 'Puffin Bay Firefox %s installed at %s\n' "$version" "$launcher"
