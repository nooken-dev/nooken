#!/usr/bin/python3
"""Cross-display clipboard checks. Only private sockets, test data and profiles."""

import argparse
import ctypes as c
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from test_wayland import bind

TEXT = "Puffin Bay 🐧\n复制 & paste.\nStraße"
SECOND = "A second selection — 42"
WEB = "Browser → Linux\nこんにちは"
LARGE = "Ω" * 150_000
FILES = b"file:///tmp/puffin%20one.txt\r\nfile:///tmp/puffin-two.txt\r\n"
RICH = b"<strong>puffin-markup</strong>"


def gtk_app():
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    display = Path(os.environ["WAYLAND_DISPLAY"])
    assert display.is_socket() and display.parent.parent == runtime
    assert display.match("puffin-??????/wayland") and "WAYLAND_SOCKET" not in os.environ
    if os.environ["GDK_BACKEND"] == "x11":
        assert Path(os.environ["XAUTHORITY"]).parent == display.parent
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, GdkPixbuf, Gtk

    win = Gtk.Window(title="ready")
    win.set_default_size(440, 260)
    view = Gtk.TextView()
    win.add(view)
    win.connect("destroy", Gtk.main_quit)
    clip = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
    buffer = view.get_buffer()
    names = {TEXT: "first", SECOND: "second", WEB: "web"}
    buffer.connect("changed", lambda b: win.set_title(names.get(
        b.get_text(*b.get_bounds(), True), "other")))

    # PyGObject doesn't expose gtk_clipboard_set_with_data. Use libgtk directly
    # for the same text/uri-list + HTML offer a native file manager can publish.
    class Target(c.Structure):
        _fields_ = [("target", c.c_char_p), ("flags", c.c_uint), ("info", c.c_uint)]

    gtk = c.CDLL("libgtk-3.so.0")
    ptr = c.c_void_p
    gtk.gtk_selection_data_get_target.argtypes = [ptr]
    gtk.gtk_selection_data_get_target.restype = ptr
    gtk.gtk_selection_data_set.argtypes = [ptr, ptr, c.c_int, c.c_char_p, c.c_int]
    gtk.gtk_clipboard_set_with_data.argtypes = [ptr, ptr, c.c_uint, ptr, ptr, ptr]
    targets = (Target * 2)(Target(b"text/uri-list", 0, 0), Target(b"text/html", 0, 1))

    @c.CFUNCTYPE(None, ptr, ptr, c.c_uint, ptr)
    def get_data(_clip, data, info, _user):
        raw = (FILES, RICH)[info]
        gtk.gtk_selection_data_set(data, gtk.gtk_selection_data_get_target(data),
                                   8, raw, len(raw))

    def key(_win, ev):
        k = Gdk.keyval_name(ev.keyval)
        if k in ("F1", "F2", "F3"):
            buffer.set_text({"F1": TEXT, "F2": SECOND, "F3": ""}[k])
            buffer.select_range(*buffer.get_bounds())
            win.set_title("selected" if k != "F3" else "blank")
        elif k == "F4":
            clip.clear()
            win.set_title("cleared")
        elif k == "F5":
            win.set_title("unexpected" if clip.wait_for_text() else "empty")
        elif k == "F6":
            clip.set_text(LARGE, -1)
            win.set_title("large-copy")
        elif k == "F7":
            win.set_title("large" if clip.wait_for_text() == LARGE else "wrong")
        elif k == "F8":
            pix = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, 17, 11)
            pix.fill(0x123456FF)
            clip.set_image(pix)
            win.set_title("image-copy")
        elif k == "F9":
            pix = clip.wait_for_image()
            ok = pix and (pix.get_width(), pix.get_height()) == (17, 11)
            win.set_title("image" if ok and pix.get_pixels()[:3] == b"\x12\x34\x56" else "wrong")
        elif k == "F10":
            assert gtk.gtk_clipboard_set_with_data(hash(clip), targets, 2, get_data, None, None)
            win.set_title("formats-copy")
        elif k in ("F11", "F12"):
            mime, expected = ("text/uri-list", FILES) if k == "F11" else ("text/html", RICH)
            data = clip.wait_for_contents(Gdk.Atom.intern(mime, False))
            win.set_title(mime if data and expected in data.get_data() else "wrong")
        else:
            return False
        return True

    win.connect("key-press-event", key)
    win.show_all()
    view.grab_focus()
    Gtk.main()


def library(path):
    lib = bind(path)
    ptr = c.c_void_p
    for name, result, args in [
        ("clipboard_create", ptr, ()), ("clipboard_join", c.c_int, (ptr, ptr)),
        ("clipboard_destroy", None, (ptr,)), ("poll_covered", c.c_int, (ptr,)),
        ("xdisplay", c.c_char_p, (ptr,)), ("xauthority", c.c_char_p, (ptr,)),
    ]:
        fn = getattr(lib, "pb_" + name)
        fn.restype, fn.argtypes = result, args
    return lib


class Session:
    def __init__(self, lib, root):
        self.lib, self.root = lib, root
        self.active = None
        self.displays = {}
        self.clip = lib.pb_clipboard_create()
        assert self.clip

    def wait(self, condition, reason="", seconds=6):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            for d in self.displays:
                (self.lib.pb_poll if self.active == d else self.lib.pb_poll_covered)(d)
            if condition():
                return
            time.sleep(.002)
        raise AssertionError((reason, [(self.lib.pb_title(d), p.poll())
                                       for d, p in self.displays.items()]))

    def settle(self, seconds=.08):
        when = time.monotonic() + seconds
        self.wait(lambda: time.monotonic() >= when)

    def title(self, d, name):
        self.wait(lambda: self.lib.pb_title(d).startswith(name.encode()), name)

    def focus(self, d):
        if self.active != d:
            if self.active:
                self.lib.pb_focus(self.active, 0)
            self.active = d
            self.lib.pb_focus(d, 1)
            self.settle()

    def key(self, d, key, ctrl=False, title=None):
        self.focus(d)
        if ctrl:
            self.lib.pb_key(d, 29, 1)
        self.lib.pb_key(d, key, 1)
        self.lib.pb_key(d, key, 0)
        if ctrl:
            self.lib.pb_key(d, 29, 0)
        if title:
            self.title(d, title)
        else:
            self.settle()

    def paste(self, d, title):
        self.key(d, 61, title="blank")
        self.key(d, 47, ctrl=True, title=title)

    def launch(self, kind="gtk", clip=None):
        lib = self.lib
        browser = kind in ("chrome", "firefox")
        d = lib.pb_create(960, 640) if browser else lib.pb_create(440, 260)
        assert d
        if clip is None:
            clip = self.clip
        if clip:
            assert lib.pb_clipboard_join(d, clip) == 1
            assert lib.pb_clipboard_join(d, clip) == 0
        work = Path(tempfile.mkdtemp(dir=self.root))
        env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(d).decode(),
                   GDK_BACKEND="wayland", GTK_CSD="0", NO_AT_BRIDGE="1",
                   XDG_CONFIG_HOME=str(work / "config"), XDG_DATA_HOME=str(work / "data"),
                   XDG_CACHE_HOME=str(work / "cache"), GSETTINGS_BACKEND="memory",
                   MOZ_CRASHREPORTER_DISABLE="1", LIBGL_ALWAYS_SOFTWARE="1")
        for name in ("DISPLAY", "WAYLAND_SOCKET", "LD_PRELOAD", "DBUS_SESSION_BUS_ADDRESS"):
            env.pop(name, None)
        cmd = [sys.executable, str(Path(__file__).resolve()), "--gtk"]
        if kind == "x11":
            env.update(GDK_BACKEND="x11", DISPLAY=lib.pb_xdisplay(d).decode(),
                       XAUTHORITY=lib.pb_xauthority(d).decode())
        if browser:
            from test_browser import PREFS
            profile = work / "profile"
            profile.mkdir()
            (profile / "user.js").write_text(PREFS)
            page = work / "clipboard.html"
            page.write_text(f"""<!doctype html><meta charset=utf-8><title>ready</title>
                <textarea autofocus style="height:90vh;width:90vw">{WEB}</textarea>
                <script>
                const box = document.querySelector('textarea');
                box.onfocus = () => document.title = 'focused';
                box.oncopy = () => document.title = 'copied';
                box.oninput = () => document.title =
                    box.value === '{SECOND}' ? 'received' : 'wrong';
                </script>""")
            env["PUFFIN_FIREFOX_PROFILE"] = str(profile)
            cmd = [Path.home() / ".local/bin/puffin-firefox", page.as_uri()]
            if kind == "chrome":
                env["HOME"] = str(work)
                cmd = ["/usr/bin/google-chrome-stable", "--ozone-platform=wayland",
                       "--disable-gpu", "--no-first-run", "--no-default-browser-check",
                       "--disable-background-networking", "--proxy-server=127.0.0.1:9",
                       "--user-data-dir=" + str(profile), page.as_uri()]
        self.displays[d] = subprocess.Popen(cmd, cwd=work, env=env)
        self.focus(d)
        if browser:
            self.wait(lambda: lib.pb_title(d).startswith((b"ready", b"focused")), kind, 15)
            self.settle(1.25)
            lib.pb_motion(d, 380, 340)
            lib.pb_button(d, 272, 1)
            lib.pb_button(d, 272, 0)
            self.title(d, "focused")
        else:
            self.title(d, "ready")
        return d

    def close(self, d):
        self.lib.pb_close(d)
        self.wait(lambda: self.displays[d].poll() is not None, "clean close")
        assert self.displays.pop(d).returncode == 0
        self.lib.pb_destroy(d)
        if self.active == d:
            self.active = None

    def finish(self):
        for d, proc in self.displays.items():
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)
            self.lib.pb_destroy(d)
        self.lib.pb_clipboard_destroy(self.clip)

def exercise(s, options):
    lib = s.lib
    a = s.launch()
    s.key(a, 59, title="selected")
    s.key(a, 46, ctrl=True)
    b = s.launch()
    s.paste(b, "first")
    print("PASS GTK copy → later launch; multiline UTF-8 from a covered source", flush=True)
    other = lib.pb_clipboard_create()
    try:
        isolated = s.launch(clip=other)
        s.key(isolated, 63, title="empty")
        s.key(isolated, 60, title="selected")
        s.key(isolated, 46, ctrl=True)
        s.paste(b, "first")
        lib.pb_clipboard_destroy(other)
        other = None
        s.close(isolated)
    finally:
        lib.pb_clipboard_destroy(other)
    standalone = s.launch(clip=False)
    s.key(standalone, 63, title="empty")
    s.close(standalone)
    print("PASS other game sessions and unjoined clients stay isolated", flush=True)
    s.key(b, 60, title="selected")
    # Blur immediately after Ctrl+C. Deliberately do not poll until after
    # focus switches: the previous app still needs to publish this copy.
    for key, pressed in ((29, 1), (46, 1), (46, 0), (29, 0)):
        lib.pb_key(b, key, pressed)
    s.paste(a, "second")
    s.key(b, 62, title="cleared")
    s.key(a, 63, title="empty")
    print("PASS reverse direction, replacement, focus churn and clearing", flush=True)
    s.key(a, 66, title="image-copy")
    s.key(b, 67, title="image")
    s.key(a, 68, title="formats-copy")
    s.key(b, 87, title="text/uri-list")
    s.key(b, 88, title="text/html")
    print("PASS GTK image pixels, text/uri-list and text/html", flush=True)
    s.key(a, 64, title="large-copy")
    s.key(b, 65, title="large")
    s.settle(.3)
    s.close(a)
    s.key(b, 61, title="blank")
    s.key(b, 65, title="large")
    print("PASS 300 KB text while open and after owner exits", flush=True)
    if options.x11:
        x = s.launch("x11")
        s.key(x, 59, title="selected")
        s.key(x, 46, ctrl=True)
        s.paste(b, "first")
        s.key(b, 60, title="selected")
        s.key(b, 46, ctrl=True)
        s.paste(x, "second")
        s.close(x)
        print("PASS Xwayland ↔ Wayland", flush=True)
    for kind in options.browser:
        browser = s.launch(kind)
        s.key(browser, 30, ctrl=True)
        s.key(browser, 46, ctrl=True, title="copied")
        s.paste(b, "web")
        s.key(b, 60, title="selected")
        s.key(b, 46, ctrl=True)
        s.key(browser, 30, ctrl=True)
        s.key(browser, 47, ctrl=True, title="received")
        s.close(browser)
        print(f"PASS {kind} ↔ GTK with real Ctrl+C and Ctrl+V", flush=True)
    s.close(b)


if __name__ == "__main__":
    if sys.argv[1:] == ["--gtk"]:
        gtk_app()
        sys.exit(0)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", nargs="?", type=Path,
                        default=Path(__file__).parent / "build/libpuffin_wayland.so")
    parser.add_argument("--x11", action="store_true")
    parser.add_argument("--browser", choices=("chrome", "firefox"), action="append", default=[])
    opts = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="pb-clip-") as runtime:
        os.environ.update(XDG_RUNTIME_DIR=runtime, XKB_DEFAULT_LAYOUT="us")
        count = len(os.listdir("/proc/self/fd"))
        session = Session(library(opts.library), runtime)
        try:
            exercise(session, opts)
        finally:
            session.finish()
        assert len(os.listdir("/proc/self/fd")) == count, "clipboard leaked a descriptor"
        print("PASS clean teardown")
