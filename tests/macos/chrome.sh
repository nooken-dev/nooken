#!/bin/bash
# Use a separate Chrome process and a unique, local document. The game
# checks both the process ID and the title before it binds or sends input.
set -euo pipefail
cd "$(dirname "$0")"
app=${1:-"$HOME/Applications/Puffin Bay Preview.app"}
chrome="/Applications/Google Chrome.app"
bin="$chrome/Contents/MacOS/Google Chrome"
[[ -x $bin ]] || { echo "Google Chrome is not installed."; exit 1; }
codesign --verify --strict --deep "$app"
if pgrep -x 'Puffin Bay Preview' >/dev/null; then echo "Close the preview before testing."; exit 1; fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/puffin-chrome.XXXXXXXX")
stage=$(cd "$stage" && pwd -P)
identity=$(stat -f '%d:%i' "$stage")
profile="$stage/profile"
# Chrome shortens long Mac window titles in the middle. Use a random
# 36-character nonce made from narrow glyphs so the full ID survives.
token=$(python3 -c 'import secrets; print("".join(secrets.choice("ilt1fjt") for _ in range(36)))')
page="$stage/check.html"
mkdir "$profile"
cp ../../game/assets/art/samples/Tour.bin "$stage/Tour.mp4"
cat >"$page" <<HTML
<!doctype html><meta charset="utf-8">
<title>Puffin Bay Window Check $token</title>
<style>
  body { margin:0; background:#113d40; color:white; font:16px system-ui }
  video { width:100vw; height:100vh; object-fit:cover; position:fixed }
  button { position:fixed; inset:17% 29% 35%; color:white; font:700 20px system-ui; background:#112d3bb0;
           border-radius:20px; border:1px solid #ddffff }
  aside { position:fixed; top:10px; right:8px; padding:15px; background:white; color:#103b3b; border-radius:12px }
  footer { position:fixed; bottom:10px; left:10px; background:#123636; padding:11px; border-radius:9px }
  #indicator { position:fixed; bottom:8px; right:8px; width:42px; height:42px; background:#13ea69 }
  aside:not([hidden]) ~ #indicator { background:#fa1299 }
</style>
<video autoplay loop playsinline muted src="Tour.mp4"></video>
<button>Video settings</button>
<aside hidden>Playback speed<br><select><option>1</option><option>1.5</option><option>2</option></select></aside>
<footer>Starting playback</footer><div id="indicator"></div>
<script>
  const menu = document.querySelector("aside"), video = document.querySelector("video")
  let clicks = 0, typed = false, frames = 0
  function frame() { frames++; video.requestVideoFrameCallback(frame) }
  video.requestVideoFrameCallback(frame)
  function report() {
    const label = (clicks ? "Clicked " : "") + (typed ? "Typed " : "") + (menu.hidden ? "Closed" : "Open")
    if (clicks || typed) document.title = label + " #" + frames
    document.querySelector("footer").textContent = "Chrome · Frame " + frames + " · " + label
  }
  document.querySelector("button").onclick = () => { clicks++; menu.hidden = !menu.hidden; report() }
  document.querySelector("select").onchange = e => { video.playbackRate = Number(e.target.value) }
  document.addEventListener("keydown", e => { if (e.key.toLowerCase() === "p") { typed = true; report() } })
  setInterval(report, 250)
</script>
HTML
client() {
    ps -ax -o pid,command | awk -v exe="$bin --user-data-dir=$profile " -v page="--new-window file://$page" \
        'index($0,exe) && index($0,page) && $2=="/Applications/Google" {print $1}'
}
cleanup() {
    local id
    id=$(client)
    if [[ $id =~ ^[0-9]+$ ]]; then kill -TERM "$id" || true; fi
    # Chrome can take a moment to flush the temporary profile on exit.
    for attempt in {1..50}; do
        [[ -n $(client) ]] || break
        sleep .1
    done
    if [[ -z $(client) && -d $stage && ! -L $stage && $(stat -f '%d:%i' "$stage") == "$identity" ]]; then
        rm -rf -- "$stage"
    fi
}
trap cleanup EXIT
open -n "$chrome" --args --user-data-dir="$profile" --no-first-run --no-default-browser-check \
    --disable-sync --disable-background-networking --disable-extensions --disable-component-update \
    --window-size=780,540 --window-position=160,112 --new-window "file://$page"
sleep 3
pid=$(client)
[[ $pid =~ ^[0-9]+$ ]] || { echo "Could not identify the isolated Chrome process."; exit 1; }
open -n -W "$app" --args --windowed --resolution 1600x960 --log-file "$stage/check.log" -- \
    --verify-mac-window --chrome-fixture "$pid" "$token"
cat "$stage/check.log"
grep -Fq 'Mac check 17  []' "$stage/check.log"
