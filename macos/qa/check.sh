#!/bin/bash
# Run against the installed .app so macOS applies the user's actual grants.
# Only use a disposable client with the fixture bundle ID and title.
set -euo pipefail
cd "$(dirname "$0")"
web=false
if [[ ${1:-} == --browser ]]; then web=true; shift; fi
app=${1:-"$HOME/Applications/Puffin Bay Preview.app"}
codesign --verify --deep --strict "$app"
if pgrep -x 'Puffin Bay Preview' >/dev/null || pgrep -x WindowFixture >/dev/null; then
    echo "Close the running preview or window fixture before this test."
    exit 1
fi
base=${TMPDIR:-/tmp}
if $web; then base="$HOME/Library/Caches"; fi
stage=$(mktemp -d "$base/puffin-window.XXXXXXXX")
stage=$(cd "$stage" && pwd -P)
fixture="$stage/WindowFixture.app"
args=(--verify-mac-window)
if $web; then
    # Exercise the real launch path. The picker indexes the user's Applications
    # directory. Never replace a pre-existing application, even a broken link.
    target="$HOME/Applications/Puffin Bay Window Check.app"
    [[ ! -e $target && ! -L $target ]] || { echo "Test name already in use."; exit 1; }
    bash ../browser/build.sh "$fixture" --fixture
    mkdir -p "$HOME/Applications"
    identity=$(stat -f '%d:%i' "$fixture")
    mv -n "$fixture" "$target"
    [[ ! -e $fixture ]]
    fixture="$target"
    args+=(--launch-fixture)
else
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
    identity=$(stat -f '%d:%i' "$fixture")
fi
cleanup() {
    [[ -d $fixture && ! -L $fixture && $(stat -f '%d:%i' "$fixture") == "$identity" ]] || return 0
    for pid in $(pgrep -x WindowFixture || true); do
        if [[ $(ps -p "$pid" -o command=) == "$fixture/Contents/MacOS/WindowFixture" ]]; then
            kill -TERM "$pid" || true
        fi
    done
    if $web; then mv "$fixture" "$stage/WindowFixture.app"; fi
}
trap cleanup EXIT
if ! $web; then
    open -n --stderr "$stage/client.log" "$fixture"
    for attempt in {1..60}; do
        if grep -q 'Window ready' "$stage/client.log" 2>/dev/null; then break; fi
        sleep .1
    done
    grep -q 'Window ready' "$stage/client.log"
fi
open -n -W "$app" --args --windowed --resolution 1600x960 --log-file "$stage/check.log" -- "${args[@]}"
if ! $web; then cat "$stage/client.log"; fi
cat "$stage/check.log"
profile=$(sed -n 's/^Diagnostic profile //p' "$stage/check.log" | head -1)
if [[ -z $profile || ! -f "$profile/mac-check.json" ]]; then
    echo "The test did not finish. Check both access grants and relaunch the app."
    exit 1
fi
cat "$profile/mac-check.json"
echo
echo "Test profile at $profile"
checks=13
if $web; then
    checks=11
else
    grep -Fq 'Background hover before click' "$stage/client.log"
    grep -Fq 'Pointer left selected window' "$stage/client.log"
fi
grep -Fq "Mac check $checks  []" "$stage/check.log"
