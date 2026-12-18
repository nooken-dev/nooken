#!/usr/bin/python3
"""Opt-in offline real-device check. Briefly opens both camera and microphone."""

import argparse
import ctypes as c
import os
from pathlib import Path
import subprocess
import tempfile
import time

from test_wayland import bind


PAGE = """<!doctype html><meta http-equiv="Content-Security-Policy"
  content="default-src 'none'; script-src 'unsafe-inline'; media-src blob:">
<title>Waiting for capture</title><video autoplay muted playsinline></video>
<script>
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
async function check() {
  const stream = await navigator.mediaDevices.getUserMedia({
    audio: true, video: {width: {ideal:1280}, height: {ideal:720}}
  });
  const audio = new AudioContext();
  const player = document.querySelector("video");
  try {
    const analyzer = audio.createAnalyser();
    audio.createMediaStreamSource(stream).connect(analyzer);
    await audio.resume();
    player.srcObject = stream;
    await player.play();
    const samples = new Float32Array(analyzer.fftSize);
    // Check a tiny downsample in memory. The WSL camera publishes a black
    // placeholder before capture starts, which alone must never pass.
    const pixels = new OffscreenCanvas(16, 9).getContext("2d", {willReadFrequently:true});
    let sound = false;
    let picture = false;
    for (let i=0; i<80; ++i) {
      await wait(100);
      analyzer.getFloatTimeDomainData(samples);
      sound ||= samples.some(n => Math.abs(n) > .00001);
      if (!picture) {
        pixels.drawImage(player, 0, 0, 16, 9);
        picture = pixels.getImageData(0, 0, 16, 9).data.some((v, j) => j%4 !== 3 && v > 12);
      }
      const frames = player.getVideoPlaybackQuality().totalVideoFrames;
      if (frames >= 20 && picture && sound && stream.getTracks().every(t => t.readyState === 'live' && !t.muted))
        return player.videoWidth+"x"+player.videoHeight+" "+frames+" frames + live mic";
    }
    throw Error("frames="+player.getVideoPlaybackQuality().totalVideoFrames+" picture="+picture+" sound="+sound);
  } finally {
    stream.getTracks().forEach(track => track.stop());
    player.srcObject = null;
    await audio.close();
  }
}
(async () => {
  const first = await check();
  await wait(1400);
  document.title = "PASS "+first+" / reopened "+await check();
})().catch(err => document.title = 'FAIL '+err.name+' '+err.message);
</script>"""


def exercise(lib, folder):
    page = folder / "media.html"
    page.write_text(PAGE)
    display = lib.pb_create(1000, 720)
    assert display
    lib.pb_focus(display, 1)
    env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(display).decode(),
               HOME=str(folder), XDG_CONFIG_HOME=str(folder / "config"),
               XDG_DATA_HOME=str(folder / "data"), XDG_CACHE_HOME=str(folder / "cache"))
    env.pop("DISPLAY", None)
    # Scope consent to this disposable offline process. No fake tracks,
    # remote pages, screenshots, playback through speakers or user cookies.
    command = ["/usr/bin/google-chrome-stable", "--ozone-platform=wayland",
               "--disable-gpu", "--no-first-run", "--no-default-browser-check",
               "--disable-background-networking", "--proxy-server=127.0.0.1:9",
               "--auto-accept-camera-and-microphone-capture",
               "--autoplay-policy=no-user-gesture-required",
               "--user-data-dir=" + str(folder / "profile"), page.as_uri()]
    size = c.c_int(), c.c_int(), c.c_ulonglong()
    refs = tuple(map(c.byref, size))
    proc = None
    try:
        proc = subprocess.Popen(command, env=env, cwd=folder)
        deadline = time.monotonic() + 35
        title = ""
        while time.monotonic() < deadline:
            assert lib.pb_poll(display) >= 0 and proc.poll() is None
            if lib.pb_frame(display, *refs):
                title = lib.pb_title(display).decode(errors="replace")
                if title.startswith(("PASS ", "FAIL ")):
                    break
            time.sleep(.01)
        assert title.startswith("PASS "), title
        print(title)
    finally:
        if proc and proc.poll() is None:
            lib.pb_close(display)
            end = time.monotonic() + 5
            while proc.poll() is None and time.monotonic() < end:
                lib.pb_poll(display)
                time.sleep(.01)
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)
        lib.pb_destroy(display)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="puffin-media-") as tmp:
        exercise(bind(args.library), Path(tmp))
