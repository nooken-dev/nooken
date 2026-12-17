#!/bin/bash
# Run against the installed .app so macOS applies the user's actual grants.
# The independent Cocoa window is the only input target. It expires in 2 min.
set -euo pipefail
cd "$(dirname "$0")"
app=${1:-"$HOME/Applications/Puffin Bay Preview.app"}
codesign --verify --deep --strict "$app"
if pgrep -x 'Puffin Bay Preview' >/dev/null || pgrep -x WindowFixture >/dev/null; then
    echo "Close the running preview or window fixture before this test."
    exit 1
fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/puffin-window.XXXXXXXX")
fixture="$stage/WindowFixture.app"
mkdir -p "$fixture/Contents/MacOS"
plist="$fixture/Contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string local.puffinbay.windowfixture "$plist"
plutil -insert CFBundleExecutable -string WindowFixture "$plist"
plutil -insert CFBundleName -string WindowFixture "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
xcrun clang -O2 -Wall -fobjc-arc -mmacosx-version-min=14.0 -framework Cocoa \
    WindowFixture.m -o "$fixture/Contents/MacOS/WindowFixture"
codesign -fs - "$fixture"
open -n "$fixture"
open -n -W "$app" --args --windowed --resolution 1600x960 --log-file "$stage/check.log" -- --verify-mac-window
cat "$stage/check.log"
profile=$(sed -n 's/^Diagnostic profile //p' "$stage/check.log" | head -1)
if [[ -z $profile || ! -f "$profile/mac-check.json" ]]; then
    echo "The test did not finish. Check both access grants and relaunch the app."
    exit 1
fi
cat "$profile/mac-check.json"
echo
echo "Test profile at $profile"
grep -Fq 'Mac check 10  []' "$stage/check.log"
