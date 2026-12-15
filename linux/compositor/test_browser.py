#!/usr/bin/python3
"""Validate native Firefox over a private display, using an offline local page."""

import ctypes as c
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from test_wayland import bind

PAGE = """<!doctype html><title>Puffin ready</title>
<style>
  body { margin:0; height:400vh; background:#173e59 }
  input { width:100vw; height:90vh; padding:0; border:0; background:#173e59;
          color:white; font-size:24px; text-align:center }
</style>
<input placeholder="Click and type" autocomplete="off">
<script>
let input = document.querySelector("input");
input.onfocus = () => document.title = "Puffin focused";
input.oninput = () => document.title = "Puffin input " + input.value;
input.onkeydown = e => { if (e.key === "Enter") location.href = "second.html" };
addEventListener("keyup", e => {
  if (e.key === "Escape" && !e.shiftKey) document.title = "Puffin escaped";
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


def exercise(lib, path):
    profile = path / "check-profile"
    profile.mkdir()
    (profile / "user.js").write_text(PREFS)
    page = path / "check.html"
    page.write_text(PAGE)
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
    browser = Path.home() / ".local/bin/puffin-firefox"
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

    try:
        proc = subprocess.Popen([browser, page.as_uri()], env=env, cwd=path)
        wait(rendered, "Rendered local page")
        lib.pb_resize(d, 1080, 768)
        wait(lambda p: (args[0].value, args[1].value) == (1080, 768) and rendered(p),
             "Resized browser")
        settle = time.monotonic() + 1.4
        wait(lambda p: time.monotonic() >= settle and rendered(p), "Browser UI ready")
        lib.pb_motion(d, 300., 380.)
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
    so = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "build/libpuffin_wayland.so"
    with tempfile.TemporaryDirectory(prefix="browser-") as folder:
        exercise(bind(so), Path(folder))
    print("PASS private Wayland Firefox")
