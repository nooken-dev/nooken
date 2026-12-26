#!/usr/bin/python3
"""Validate native Firefox or Chrome on a private display and offline page."""

import argparse
import ctypes as c
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from test_wayland import DEFAULT_LIBRARY, Cursor, bind, cursor

PAGE = """<!doctype html><title>Puffin ready</title>
<style>
  body { margin:0; height:400vh; background:#173e59 }
  input { width:100vw; height:90vh; padding:0; border:0; background:#173e59;
          color:white; font-size:24px; text-align:center }
</style>
<input placeholder="Click and type" autocomplete="off">
<dialog aria-label="Image preview"><img alt="Preview" width="180" height="180"
  src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"></dialog>
<script>
let input = document.querySelector("input");
let preview = document.querySelector("dialog");
let pressed = new Set();
let closingPreview = false;
input.onfocus = () => document.title = "Puffin focused";
input.oninput = () => document.title = "Puffin input " + input.value;
input.addEventListener("paste", async event => {
  const image = Array.from(event.clipboardData.files).find(file => file.type === "image/png");
  if (!image) return;
  event.preventDefault();
  const bitmap = await createImageBitmap(image);
  document.title = "Puffin PNG " + bitmap.width + "x" + bitmap.height;
  bitmap.close();
});
input.onkeydown = e => { if (e.key === "Enter") location.href = "second.html" };
addEventListener("keydown", e => {
  if (["F8", "F9", "F11"].includes(e.key)) {
    e.preventDefault();
    pressed.add(e.key);
    if (e.key === "F8") preview.showModal();
  }
  if (e.key === "Escape" && preview.open) {
    e.preventDefault();
    closingPreview = true;
    preview.close();
  }
});
addEventListener("keyup", e => {
  if (pressed.delete(e.key)) {
    document.title = e.key === "F8" ? "Puffin preview open" : "Puffin app " + e.key;
  } else if (e.key === "Escape") {
    document.title = closingPreview ? "Puffin preview closed" : e.shiftKey ? "Puffin shifted Escape" : "Puffin escaped";
    closingPreview = false;
  }
});
window.onscroll = () => document.title = "Puffin scrolled";
</script>"""

# The workspace test checks the wheel before starting a continuous,
# controllable repaint workload on the real Firefox client.
SCROLL_PAGE = """<!doctype html><title>Puffin second</title>
<style>body { margin:0; height:500vh; background:repeating-linear-gradient(
  #163544 0 60px, #337873 60px 100px, #edd99a 100px 120px); }</style>
<script>
let moving = false;
addEventListener("scroll", () => {
  if (document.title === "Puffin second") document.title = "Puffin scrolled";
});
function step(ms) {
  if (!moving) return;
  scrollTo(0, 1.7 * innerHeight * (1 + Math.sin(ms / 950)));
  requestAnimationFrame(step);
}
addEventListener("keydown", event => {
  if (event.code !== "KeyS" || event.repeat) return;
  moving = !moving;
  document.title = moving ? "Puffin moving" : "Puffin stopped";
  if (moving) requestAnimationFrame(step);
});
</script>"""


# Desktop tests send a single keystroke as soon as they see the ready title.
# Wait for focus and an actual paint after pageshow, including across a
# Firefox process switch. Never overwrite a later response to a keystroke.
FOCUSED_SCROLL_PAGE = SCROLL_PAGE.replace("<title>Puffin second</title>", "<title>Loading</title>", 1) + """
<script>
addEventListener("pageshow", () => {
  function ready() {
    if (document.title !== "Loading") return;
    if (!document.hasFocus() || document.visibilityState !== "visible") {
      requestAnimationFrame(ready);
      return;
    }
    document.title = "Puffin second";
  }
  requestAnimationFrame(() => requestAnimationFrame(ready));
}, {once: true});
</script>"""


# Added to the installed-app test's local second page. No network video,
# DRM or user media is required for either kind of native Chrome PiP.
PICTURE = """
<video muted autoplay loop playsinline src="video.webm" style="position:fixed;top:0;left:0;width:160px"></video>
<script>
const video = document.querySelector('video');
video.onpause = () => {
  if (document.pictureInPictureElement === video) document.title = 'Puffin video paused';
};
video.onplay = () => {
  if (document.pictureInPictureElement === video) document.title = 'Puffin video playing';
};
addEventListener('keydown', async event => {
  if (event.repeat) return;
  if (event.code === 'KeyP') await video.requestPictureInPicture();
  if (event.code === 'KeyD' && window.documentPictureInPicture) {
    const picture = await window.documentPictureInPicture.requestWindow({width: 360, height: 210});
    picture.document.body.innerHTML = '<button style="width:100%;height:100vh">PiP controls</button>';
    picture.document.body.style.margin = '0';
    picture.document.querySelector('button').onclick = () => document.title = 'Puffin PiP clicked';
    picture.onpagehide = () => document.title = 'Puffin scrolled';
  }
});
</script>"""

# Match Mozilla's automated test settings only in this throwaway profile.
# No consent state or preferences in the player's profile are touched.
PREFS = """
user_pref("termsofuse.bypassNotification", true);
user_pref("browser.preonboarding.enabled", false);
user_pref("browser.aboutwelcome.experimentsGate.enabled", false);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("browser.startup.page", 0);
user_pref("browser.newtabpage.enabled", false);
user_pref("toolkit.telemetry.enabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("network.captive-portal-service.enabled", false);
user_pref("network.connectivity-service.enabled", false);
user_pref("network.proxy.type", 1);
user_pref("network.proxy.http", "127.0.0.1");
user_pref("network.proxy.http_port", 9);
user_pref("network.proxy.ssl", "127.0.0.1");
user_pref("network.proxy.ssl_port", 9);
user_pref("network.proxy.socks", "127.0.0.1");
user_pref("network.proxy.socks_port", 9);
user_pref("network.proxy.socks_remote_dns", true);
"""


# Both the compositor and the game exercise the same local browser targets.
MARKER = ('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">'
          '<rect width="16" height="16" fill="red" fill-opacity=".5"/></svg>')
CURSOR_TARGETS = """
<style>
#targets { display:flex; position:fixed; left:40vw; top:20vh }
#targets div { width:12vw; height:75vh }
</style>
<div id="targets">
  <div style="cursor:pointer">Link</div>
  <div style="cursor:none">Hidden</div>
  <div style="cursor:ew-resize">Resize</div>
  <div style="cursor:crosshair">Cross</div>
  <div style="cursor:url(marker.svg) 3 5, auto"
       onclick="this.style.cursor='url(marker.svg) 8 9, auto'">Custom</div>
</div>"""


def cursor_page(path):
    (path / "marker.svg").write_text(MARKER)
    return PAGE + CURSOR_TARGETS


def chrome_command(env, profile, url, *flags, executable="/usr/bin/google-chrome-stable"):
    # Match Client::launch's GPU selection and private Wayland display in all
    # Chrome fixtures. Only the disposable tests use the offline proxy.
    for key in ("DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY", "LIBGL_ALWAYS_SOFTWARE",
                "GALLIUM_DRIVER", "MESA_LOADER_DRIVER_OVERRIDE", "VK_DRIVER_FILES"):
        env.pop(key, None)
    if Path("/dev/dxg").exists():
        env["GALLIUM_DRIVER"] = "d3d12"
    return [executable, "--ozone-platform=wayland", "--disable-gpu-compositing",
            "--no-first-run", "--no-default-browser-check", *flags,
            "--disable-background-networking", "--proxy-server=127.0.0.1:9",
            "--user-data-dir=" + str(profile), url]


def exercise(lib, path, chrome=False):
    profile = path / "check-profile"
    profile.mkdir()
    (profile / "user.js").write_text(PREFS)
    page = path / "check.html"
    page.write_text(cursor_page(path))
    (path / "second.html").write_text("<title>Puffin second</title>Second local page")
    d = lib.pb_create(1000, 720)
    assert d
    lib.pb_focus(d, 1)
    args = c.c_int(), c.c_int(), c.c_ulonglong()
    refs = tuple(map(c.byref, args))
    env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(d).decode(),
               PUFFIN_FIREFOX_PROFILE=str(profile), GTK_CSD="0", NO_AT_BRIDGE="1",
               XDG_CONFIG_HOME=str(path / "config"), XDG_DATA_HOME=str(path / "data"),
               XDG_CACHE_HOME=str(path / "cache"), GSETTINGS_BACKEND="memory",
               MOZ_CRASHREPORTER_DISABLE="1", LIBGL_ALWAYS_SOFTWARE="1")
    env.pop("DISPLAY", None)
    env.pop("WAYLAND_SOCKET", None)
    command = [Path.home() / ".local/bin/puffin-firefox", page.as_uri()]
    if chrome:
        env["HOME"] = str(path)
        command = chrome_command(env, profile, page.as_uri())
    proc = None

    def wait(test, description):
        end = time.monotonic() + 15
        while time.monotonic() < end:
            assert lib.pb_poll(d) >= 0, "Wayland window closed early"
            assert proc.poll() is None, "Firefox exited early"
            frame = lib.pb_frame(d, *refs)
            if frame and test(frame):
                print(description, tuple(a.value for a in args), flush=True)
                return
            time.sleep(.004)
        raise AssertionError((description, lib.pb_title(d), tuple(a.value for a in args)))

    def rendered(pixels):
        w, h, _ = (a.value for a in args)
        # A single pixel in the input area, away from text, proves that the
        # page reached the final RGBA image in addition to updating its title.
        at = (w * (h // 2) + w // 4) * 4
        return (lib.pb_title(d).startswith(b"Puffin ready")
                and c.string_at(pixels + at, 4) == bytes.fromhex("173e59ff"))

    def square_top_corners(pixels):
        # Chrome's default tab-strip color should reach both ends of the top row.
        w = args[0].value
        return all(c.string_at(pixels + edge * 4, 4) == c.string_at(pixels + inside * 4, 4)
                   for edge, inside in ((0, 16), (w - 1, w - 17)))

    try:
        proc = subprocess.Popen(command, env=env, cwd=path)
        wait(rendered, "Rendered local page")
        if chrome:
            wait(square_top_corners, "Square Chrome corners on open")
        lib.pb_resize(d, 1080, 768)
        wait(lambda p: (args[0].value, args[1].value) == (1080, 768) and rendered(p),
             "Resized browser")
        if chrome:
            wait(square_top_corners, "Square Chrome corners after resize")
        settle = time.monotonic() + 1.4
        wait(lambda p: time.monotonic() >= settle and rendered(p), "Browser UI ready")
        # Firefox uses cursor images. Chrome uses named wp_cursor_shape_v1
        # requests. Both should respond to passive pointer motion.
        styles = []
        targets = [(300, 9), (450, 4), (600, -1), (710, 26), (830, 8), (960, 0), (300, 9)]
        for x, shape in targets:
            lib.pb_motion(d, x, 380.)
            expected = [shape] if chrome or shape == -1 else [shape, 0]
            settle = time.monotonic() + .12
            wait(lambda _: time.monotonic() >= settle and cursor(lib, d)[1] in expected,
                 f"Cursor {shape}")
            styles.append(cursor(lib, d)[1:])
            if shape == 0:
                info = Cursor()
                lib.pb_cursor(d, 0, c.byref(info))
                assert (info.x, info.y, info.width, info.height) == (3, 5, 16, 16)
                assert styles[-1][1] == bytes.fromhex("ff000080") * 256
                serial = lib.pb_cursor(d, 0, c.byref(info))
                lib.pb_button(d, 272, 1)
                lib.pb_button(d, 272, 0)

                def moved(_):
                    current = lib.pb_cursor(d, serial, c.byref(info))
                    return current != serial and info.shape == 0 and (info.x, info.y) == (8, 9)

                wait(moved, "Hotspot changes without motion")
        assert styles[0] == styles[-1] and len(set(styles)) == 6
        print("PASS text, link, hidden, resize, crosshair, custom and restored text cursor")
        lib.pb_button(d, 272, 1)
        lib.pb_button(d, 272, 0)
        wait(lambda _: lib.pb_title(d).startswith(b"Puffin focused"), "Clicked input")
        for evdev in (30, 48, 46):
            lib.pb_key(d, evdev, 1)
            lib.pb_key(d, evdev, 0)
        wait(lambda _: lib.pb_title(d).startswith(b"Puffin input abc"), "Typed abc")
        lib.pb_scroll(d, 0., 45.)
        wait(lambda _: lib.pb_title(d).startswith(b"Puffin scrolled"), "Scrolled page")
        lib.pb_key(d, 28, 1)
        lib.pb_key(d, 28, 0)
        wait(lambda _: lib.pb_title(d).startswith(b"Puffin second"), "Navigated to second page")
        lib.pb_close(d)
        end = time.monotonic() + 8
        while proc.poll() is None and time.monotonic() < end:
            lib.pb_poll(d)
            time.sleep(.01)
        assert proc.poll() == 0, "Firefox did not close normally"
    finally:
        if proc and proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=5)
        lib.pb_destroy(d)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path, nargs="?",
                        default=DEFAULT_LIBRARY)
    parser.add_argument("--chrome", action="store_true", help="Run in Google Chrome in place of Firefox")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="browser-") as folder:
        exercise(bind(args.library), Path(folder), args.chrome)
    print("PASS private Wayland", "Chrome" if args.chrome else "Firefox")
