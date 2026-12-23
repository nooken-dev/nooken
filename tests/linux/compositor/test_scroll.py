#!/usr/bin/python3
"""Check that wheel and touchpad scrolling reach a real GTK app as a Mac user expects.

A wheel notch arrives as one 15-unit step. Touchpad travel arrives pixel for
pixel from a touchpad source, and lift-off arrives as a scroll-stop event so
the app can glide (kinetic scrolling).
"""

import ctypes as c
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

DEFAULT_LIBRARY = Path(__file__).resolve().parents[3] / "platform/linux/compositor/build/libpuffin_wayland.so"
FINGER = 1


def client():
    import gi

    gi.require_version("Gdk", "3.0")
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gdk, Gtk

    win = Gtk.Window(title="Ready")
    area = Gtk.EventBox()
    area.add_events(Gdk.EventMask.SCROLL_MASK | Gdk.EventMask.SMOOTH_SCROLL_MASK)
    win.add(area)
    win.set_default_size(320, 200)
    win.connect("destroy", Gtk.main_quit)
    seen = []

    def scroll(_widget, event):
        source = event.get_source_device().get_source().value_nick
        if event.is_scroll_stop_event():
            seen.append(f"stop:{source}")
        else:
            _ok, dx, dy = event.get_scroll_deltas()
            seen.append(f"{dy:g}:{source}")
        win.set_title(" ".join(seen))
        return True

    area.connect("scroll-event", scroll)
    win.show_all()
    Gtk.main()


def main():
    os.environ["XKB_DEFAULT_LAYOUT"] = "us"
    lib = c.CDLL(str((Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_LIBRARY).resolve()))
    p, i, f = c.c_void_p, c.c_int, c.c_double
    for name, result, types in [
        ("create", p, (i, i)), ("destroy", None, (p,)), ("poll", i, (p,)),
        ("title", c.c_char_p, (p,)), ("socket", c.c_char_p, (p,)), ("focus", None, (p, i)),
        ("motion", None, (p, f, f)), ("scroll", None, (p, f, f)),
        ("scroll_from", None, (p, f, f, i)),
    ]:
        fn = getattr(lib, "pb_" + name)
        fn.restype, fn.argtypes = result, types

    with tempfile.TemporaryDirectory() as runtime:
        os.environ["XDG_RUNTIME_DIR"] = runtime
        display = lib.pb_create(320, 200)
        assert display
        env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(display).decode(), GDK_BACKEND="wayland")
        env.pop("WAYLAND_SOCKET", None)
        env.pop("DISPLAY", None)
        proc = subprocess.Popen([sys.executable, __file__, "--client"], env=env)

        def wait(expected):
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                assert proc.poll() is None and lib.pb_poll(display) >= 0
                if lib.pb_title(display) == expected.encode():
                    return
                time.sleep(.005)
            raise AssertionError((expected, lib.pb_title(display)))

        try:
            wait("Ready")
            lib.pb_focus(display, 1)
            lib.pb_motion(display, 160., 100.)
            for _ in range(20):
                lib.pb_poll(display)
                time.sleep(.005)
            # One wheel notch: GTK 3 reports 15 units as 1.5, as under Sway.
            lib.pb_scroll(display, 0., 15.)
            wait("1.5:mouse")
            # Touchpad travel stays pixel-precise and marks its source.
            lib.pb_scroll_from(display, 0., 7., FINGER)
            wait("1.5:mouse 0.7:touchpad")
            # No travel from the touchpad means the fingers lifted.
            lib.pb_scroll_from(display, 0., 0., FINGER)
            wait("1.5:mouse 0.7:touchpad stop:touchpad")
        finally:
            proc.terminate()
            proc.wait(timeout=3)
            lib.pb_destroy(display)
    print("PASS wheel notches, touchpad travel and touchpad lift-off reach GTK")


if __name__ == "__main__":
    client() if sys.argv[1:] == ["--client"] else main()
