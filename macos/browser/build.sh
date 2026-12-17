#!/bin/bash
# This client has no capture or input privileges. The game selects it in F8.
set -euo pipefail
cd "$(dirname "$0")"
out=${1:-"$HOME/Applications/Puffin Browser.app"}
[[ $out = /*.app && ! -e $out && ! -L $out ]] || { echo "Choose an unused absolute .app path."; exit 1; }
name="Puffin Browser"
id=local.puffinbay.browser
exe=PuffinBrowser
if [[ ${2:-} == --fixture ]]; then
    id=local.puffinbay.windowfixture
    exe=WindowFixture
    name="Puffin Bay Window Check"
fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/puffin-browser.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
contents="$stage/Browser.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
plist="$contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string "$id" "$plist"
plutil -insert CFBundleExecutable -string "$exe" "$plist"
plutil -insert CFBundleName -string "$name" "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleVersion -string 1 "$plist"
plutil -insert NSHighResolutionCapable -bool YES "$plist"
icon="$(dirname "$out")/Puffin Bay Preview.app/Contents/Resources/icon.icns"
if [[ -f $icon ]]; then
    cp "$icon" "$contents/Resources/icon.icns"
    plutil -insert CFBundleIconFile -string icon.icns "$plist"
fi
home="$contents/Resources/Home.html"
cp Home.html "$home"
if [[ $id == local.puffinbay.windowfixture ]]; then
    sed -i '' -e 's|<title>Puffin Browser</title>|<title>Puffin Bay Window Check</title>|' "$home"
    cat >>"$home" <<'HTML'
<script>
  let clicked = false, typed = false
  function update() {
    document.title = "Puffin Bay Window Check" + (clicked ? " · Clicked" : "") + (typed ? " · Typed" : "")
    document.querySelector("p").textContent = document.title
  }
  field.addEventListener("click", () => { clicked = true; update() })
  field.addEventListener("input", () => { typed = field.value.toLowerCase().includes("p"); update() })
</script>
HTML
fi
xcrun clang -O2 -Wall -fobjc-arc -mmacosx-version-min=14.0 -framework Cocoa -framework WebKit \
    Browser.m -o "$contents/MacOS/$exe"
codesign -fs - "$stage/Browser.app"
codesign --verify --strict --deep "$stage/Browser.app"
mkdir -p "$(dirname "$out")"
mv -n "$stage/Browser.app" "$out"
[[ ! -e $stage/Browser.app ]]
