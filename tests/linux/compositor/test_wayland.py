#!/usr/bin/python3
"""Exercise real GTK clients in private displays without host input or capture."""

import ctypes as c
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import time


DEFAULT_LIBRARY = Path(__file__).resolve().parents[3] / "platform/linux/compositor/build/libpuffin_wayland.so"


def gtk_client():
    import gi

    gi.require_version("Gdk", "3.0")
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gdk, Gtk

    win = Gtk.Window(title="Ready")
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    button = Gtk.Button(label="Press")
    entry = Gtk.Entry()
    box.pack_start(button, True, True, 0)
    box.pack_start(entry, True, True, 0)
    win.add(box)
    win.set_default_size(320, 200)
    win.connect("destroy", Gtk.main_quit)

    def click(_button):
        entry.grab_focus()
        win.set_title("Clicked")

    def scroll(_widget, _event):
        win.set_title("Scrolled")
        win.iconify()
        return True

    button.add_events(Gdk.EventMask.SCROLL_MASK)
    button.connect("clicked", click)
    button.connect("scroll-event", scroll)
    entry.connect("changed", lambda widget: win.set_title("Text:" + widget.get_text()))
    win.show_all()
    Gtk.main()


def gtk_tray_client():
    """Hide on close, remap once, then stay in the tray with the same process."""
    import gi

    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk, GLib

    Gtk.Settings.get_default().props.gtk_enable_animations = False
    win = Gtk.Window(title="Ready")
    win.set_default_size(320, 200)
    gdk = c.CDLL("libgdk-3.so.0")
    gdk.gdk_wayland_window_get_wl_surface.argtypes = [c.c_void_p]
    gdk.gdk_wayland_window_get_wl_surface.restype = c.c_void_p
    wl = c.CDLL("libwayland-client.so.0")
    wl.wl_proxy_marshal.restype = None

    def remap():
        win.hide()
        win.get_window().thaw_updates()
        win.set_title("Remapped")
        win.show_all()
        return False

    def hide(_window, _event):
        # Gtk.Window.hide() destroys the xdg_toplevel. Commit a null buffer
        # instead to exercise an unmapped, still allocated Wayland toplevel.
        # A focus change can have a pending configure. Acknowledge it
        # before the null commit invalidates the old configure serials.
        win.get_display().sync()
        native = win.get_window()
        native.freeze_updates()
        surface = c.c_void_p(gdk.gdk_wayland_window_get_wl_surface(hash(native)))
        assert surface
        wl.wl_proxy_marshal(surface, 1, None, 0, 0)  # wl_surface.attach
        wl.wl_proxy_marshal(surface, 6)              # wl_surface.commit
        win.get_display().flush()
        if win.get_title() == "Ready":
            GLib.timeout_add(350, remap)
        return True

    win.connect("delete-event", hide)
    win.show_all()
    GLib.timeout_add_seconds(10, Gtk.main_quit)
    Gtk.main()


class Cursor(c.Structure):
    _fields_ = [(key, c.c_int) for key in ("shape", "width", "height", "x", "y")] + [
        ("rgba", c.c_void_p)
    ]


def cursor(lib, display, known=0):
    info = Cursor()
    serial = lib.pb_cursor(display, known, c.byref(info))
    assert serial
    if serial == known:
        assert not info.rgba
        return None
    image = None
    if info.shape == 0:
        assert 0 <= info.x < info.width <= 128 and 0 <= info.y < info.height <= 128
        assert info.rgba
        image = c.string_at(info.rgba, info.width * info.height * 4)
        assert any(image[3::4])
    else:
        assert info.shape == -1 or 1 <= info.shape <= 34
        assert not info.rgba
    return serial, info.shape, image


def bind(path):
    lib = c.CDLL(str(path.resolve()))
    args = c.c_void_p
    i = c.c_int
    f = c.c_double
    pi = c.POINTER(i)
    u64 = c.c_ulonglong
    for name, result, types in [
        ("create", args, (i, i)), ("destroy", None, (args,)),
        ("poll", i, (args,)), ("poll_covered", i, (args,)),
        ("take_minimize", i, (args,)), ("title", c.c_char_p, (args,)),
        ("socket", c.c_char_p, (args,)), ("frame", args, (args, pi, pi, c.POINTER(u64))),
        ("focus", None, (args, i)), ("key", None, (args, i, i)),
        ("button", None, (args, i, i)), ("motion", None, (args, f, f)),
        ("scroll", None, (args, f, f)), ("resize", None, (args, i, i)),
        ("close", None, (args,)),
        ("cursor", u64, (args, u64, c.POINTER(Cursor))),
        ("hover", None, (args, f, f)), ("pointer_leave", None, (args,)),
    ]:
        fn = getattr(lib, "pb_" + name)
        fn.restype, fn.argtypes = result, types
    return lib


def resize_geometry(path, fixture):
    lib = bind(path)
    first = (620, 430)
    target = (1556, 348)
    expected_colors = bytes.fromhex("327894ff"), bytes.fromhex("a24b19ff")
    with tempfile.TemporaryDirectory() as runtime:
        os.environ["XDG_RUNTIME_DIR"] = runtime
        display = lib.pb_create(*first)
        assert display
        lib.pb_focus(display, 1)
        w, h, serial = c.c_int(), c.c_int(), c.c_ulonglong()
        refs = tuple(map(c.byref, (w, h, serial)))
        env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(display).decode())
        env.pop("WAYLAND_SOCKET", None)
        proc = subprocess.Popen([fixture.resolve()], env=env)

        def wait_frame(expected, previous=None, poll=lib.pb_poll):
            previous_serial = serial.value
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline:
                assert proc.poll() is None and poll(display) >= 0
                pixels = lib.pb_frame(display, *refs)
                if not pixels:
                    time.sleep(.001)
                    continue
                size = w.value, h.value
                assert size == expected or size == previous, ("intermediate resize output", size)
                if size == previous:
                    assert serial.value == previous_serial, "Published stale pixels during resize"
                if size == expected:
                    last = pixels + (w.value * h.value - 1) * 4
                    if (c.string_at(pixels, 4), c.string_at(last, 4)) == expected_colors:
                        return
                time.sleep(.001)
            raise AssertionError(("native frame", expected, (w.value, h.value)))

        try:
            wait_frame(first)
            # Growing one axis while shrinking the other lets the geometry
            # commit temporarily clamp to dimensions the app never painted.
            for poll in (lib.pb_poll, lib.pb_poll_covered, lib.pb_poll):
                lib.pb_resize(display, *target)
                wait_frame(target, first, poll)
                lib.pb_resize(display, *first)
                wait_frame(first, target, poll)
        finally:
            proc.terminate()
            proc.wait(timeout=3)
            lib.pb_destroy(display)
    print("PASS native resize delivers callbacks while retaining the previous output until matching pixels arrive")


def main():
    os.environ["XKB_DEFAULT_LAYOUT"] = "us"
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_LIBRARY
    lib = bind(path)
    lib.pb_compositor_backend.restype = c.c_char_p
    assert lib.pb_compositor_backend() == b"Smithay"
    assert lib.pb_compositor_abi_version() == 1
    print("Loaded Smithay compositor ABI 1")
    displays, children = [], []

    def size(server):
        w, h, serial = c.c_int(), c.c_int(), c.c_ulonglong()
        image = lib.pb_frame(server, c.byref(w), c.byref(h), c.byref(serial))
        if not image:
            return None
        assert serial.value and w.value > 0 and h.value > 0
        sample = c.string_at(image + (w.value * (h.value // 2) + w.value // 2) * 4, 4)
        assert sample[3] == 255, sample
        return w.value, h.value

    def wait(test, message):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            states = [lib.pb_poll(d) for d in displays]
            if test(states):
                return
            time.sleep(0.003)
        raise AssertionError((message, states, [size(d) for d in displays],
                              [lib.pb_title(d) for d in displays], [p.poll() for p in children]))

    with tempfile.TemporaryDirectory() as runtime:
        os.environ["XDG_RUNTIME_DIR"] = runtime
        try:
            assert not lib.pb_create(0, 12)
            if shutil.which("wayland-info"):
                # A 160 Hz renderer should be able to advertise the matching
                # mode to a real Wayland client. Reject malformed overrides.
                for value, expected in [("160", "160.000"), ("240000", "60.000"), ("90x", "60.000")]:
                    os.environ["NOOKEN_APP_HZ"] = value
                    display = lib.pb_create(320, 200)
                    assert display
                    displays.append(display)
                    env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(display).decode(), LC_ALL="C")
                    env.pop("WAYLAND_SOCKET", None)
                    with subprocess.Popen(["wayland-info"], env=env, stdout=subprocess.PIPE) as info:
                        wait(lambda _: info.poll() is not None, "mode query")
                        description = info.communicate()[0].decode()
                        assert info.returncode == 0 and f"refresh: {expected} Hz" in description, value
                    lib.pb_destroy(displays.pop())
                del os.environ["NOOKEN_APP_HZ"]
            for mode in ("--client", "--client", "--tray-client"):
                server = lib.pb_create(320, 200)
                assert server
                displays.append(server)
                env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(server).decode(),
                           GDK_BACKEND="wayland", GTK_CSD="0", NO_AT_BRIDGE="1",
                           GSETTINGS_BACKEND="memory", XKB_DEFAULT_LAYOUT="us")
                env.pop("DISPLAY", None)
                env.pop("WAYLAND_SOCKET", None)
                children.append(subprocess.Popen([sys.executable, __file__, mode], env=env))
            a, b, tray = displays
            assert lib.pb_socket(a) != lib.pb_socket(b)
            wait(lambda states: states == [1, 1, 1], "map")
            lib.pb_close(tray)
            wait(lambda states: states == [1, 1, -1], "unmap without destruction")
            assert size(tray) is None and children[2].poll() is None
            wait(lambda states: states[2] == 1 and lib.pb_title(tray) == b"Remapped", "remap")
            lib.pb_close(tray)
            wait(lambda states: states[2] == -1, "permanent hide")
            assert children[2].poll() is None
            children[2].terminate()
            children[2].wait(timeout=3)
            children.pop()
            lib.pb_destroy(displays.pop())
            print("GTK surfaces", size(a), size(b))
            assert cursor(lib, a)[1] == cursor(lib, b)[1] == 1
            # Hover without activating. GTK 3 submits an image surface for
            # its text caret or requests the named text shape on newer GTK.
            # No click or key is allowed on this seat yet.
            lib.pb_hover(b, 150, 150)
            # Wait for the GTK widget to replace the window's initial arrow.
            settle = time.monotonic() + .08
            wait(lambda _: time.monotonic() >= settle and cursor(lib, b)[1] in (0, 9),
                 "native GTK caret")
            serial, caret, text = cursor(lib, b)
            assert cursor(lib, b, serial) is None and cursor(lib, a)[1] == 1
            lib.pb_hover(b, 150, 50)
            lib.pb_button(b, 272, 1)
            lib.pb_button(b, 272, 0)
            def arrow(_):
                _, shape, image = cursor(lib, b)
                return shape in (0, 1) and (shape, image) != (caret, text)
            wait(arrow, "native GTK arrow")
            assert lib.pb_title(b) == b"Ready"
            lib.pb_pointer_leave(b)
            assert cursor(lib, b)[1] == 1
            print("PASS GTK pointer-only hover, native cursor images, seat isolation and leave")
            lib.pb_focus(a, 1)
            lib.pb_resize(a, 517, 321)
            wait(lambda _: size(a) == (517, 321), "resize")
            assert size(b) != size(a)
            lib.pb_motion(a, 250, 72)
            lib.pb_button(a, 272, 1)
            lib.pb_button(a, 272, 0)
            wait(lambda _: lib.pb_title(a) == b"Clicked", "pointer")
            for key, down in [(42, 1), (30, 1), (30, 0), (42, 0), (48, 1), (48, 0)]:
                lib.pb_key(a, key, down)
            wait(lambda _: lib.pb_title(a) == b"Text:Ab", "shift and typing")
            assert lib.pb_title(b) == b"Ready"
            lib.pb_scroll(a, 0., 15.)
            wait(lambda _: lib.pb_title(a) == b"Scrolled", "scroll")
            wait(lambda _: lib.pb_take_minimize(a) == 1, "GTK requests minimize")
            assert lib.pb_take_minimize(a) == 0 and lib.pb_take_minimize(b) == 0
            lib.pb_key(a, 42, 1)
            lib.pb_button(a, 272, 1)
            lib.pb_focus(a, 0)
            lib.pb_focus(b, 1)
            lib.pb_motion(b, 160., 45.)
            lib.pb_button(b, 272, 1)
            lib.pb_button(b, 272, 0)
            wait(lambda _: lib.pb_title(b) == b"Clicked", "independent focus")
            lib.pb_close(a)
            lib.pb_close(b)
            wait(lambda states: states == [-1, -1], "close")
            assert all(p.wait(timeout=3) == 0 for p in children)
        finally:
            for d in displays:
                lib.pb_destroy(d)
            for p in children:
                if p.poll() is None:
                    p.terminate()
                    p.wait(timeout=3)
        assert not list(Path(runtime).glob("puffin-*"))
    print("PASS native map, frame, resize, button, typing, wheel, focus, unmap, remap, close and cleanup")


if __name__ == "__main__":
    if sys.argv[1:] == ["--client"]:
        gtk_client()
    elif sys.argv[1:] == ["--tray-client"]:
        gtk_tray_client()
    elif len(sys.argv) == 4 and sys.argv[1] == "--resize-client":
        resize_geometry(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        main()
