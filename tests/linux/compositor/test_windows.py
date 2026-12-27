#!/usr/bin/python3
"""Multiple real GTK windows on one private Nooked display and one process."""
import argparse
import ctypes as c
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from test_wayland import DEFAULT_LIBRARY, bind

RED = "be4432"
BLUE = "1865a9"
GREEN = "38883f"
GOLD = "efbe29"


def fixture():
    # Never use a host display, including when this module is called directly.
    display = Path(os.environ["WAYLAND_DISPLAY"])
    assert display.is_socket() and display.match("nooked-??????/wayland")
    assert display.parent.parent == Path(os.environ["XDG_RUNTIME_DIR"])
    if os.environ["GDK_BACKEND"] == "x11":
        assert Path(os.environ["XAUTHORITY"]).parent == display.parent
    import gi
    gi.require_version("Gdk", "3.0")
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gdk, Gtk

    Gtk.Settings.get_default().props.gtk_enable_animations = False
    css = Gtk.CssProvider()
    css.load_from_data(("".join(
        f"#body-{color} {{ background-color: #{color}; background-image: none; }}"
        for color in (RED, BLUE, GREEN)) +
        f"menu, menuitem {{ background-color: #{GOLD}; background-image: none; }}").encode())
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), css,
                                              Gtk.STYLE_PROVIDER_PRIORITY_USER)
    windows = set()
    opened = 0

    def destroy(win):
        windows.remove(win)
        if not windows:
            Gtk.main_quit()

    def create(parent=None):
        nonlocal opened
        if parent:
            name, color, size = "dialog", GREEN, (276, 164)
            win = Gtk.Dialog(title=name, transient_for=parent, modal=True)
            win.set_destroy_with_parent(True)
            container = win.get_content_area()
        else:
            opened += 1
            name = f"window-{opened}"
            color, size = (RED, (560, 360)) if opened == 1 else (BLUE, (420, 280))
            win = Gtk.Window(title=name)
            container = win
        windows.add(win)
        win.connect("destroy", destroy)
        win.set_default_size(*size)
        body = Gtk.EventBox()
        body.set_name("body-" + color)
        body.set_vexpand(True)
        container.add(body)

        def key(_win, ev):
            if ev.keyval == Gdk.KEY_F2:
                create()
            elif ev.keyval == Gdk.KEY_F3:
                create(win)
            elif ev.keyval == Gdk.KEY_F4:
                win.iconify()
            elif ev.keyval == Gdk.KEY_F5:
                # Keep the process and display alive across a toplevel remap.
                win.hide()
                win.show_all()
                win.set_title(name + ":remapped")
            elif ev.keyval in (Gdk.KEY_F6, Gdk.KEY_F7):
                assert os.environ["GDK_BACKEND"] == "x11"
                hints = Gdk.Geometry()
                fixed = ev.keyval == Gdk.KEY_F6
                hints.min_width, hints.min_height = (280, 380) if fixed else (420, 408)
                hints.max_width, hints.max_height = 280, 380
                win.get_window().set_geometry_hints(
                    hints, Gdk.WindowHints.MIN_SIZE | Gdk.WindowHints.MAX_SIZE)
                win.set_title(name + (":sign-in" if fixed else ":chat"))
            elif ev.keyval in (Gdk.KEY_a, Gdk.KEY_b):
                win.set_title(name + ":" + Gdk.keyval_name(ev.keyval))
            else:
                return False
            return True

        def button(_body, ev):
            if ev.button == 1:
                win.set_title(name + ":click")
            elif ev.button == 3:
                menu = Gtk.Menu()
                menu.attach_to_widget(body, None)
                item = Gtk.MenuItem(label="Select")
                item.connect("activate", lambda _: win.set_title(name + ":selected"))
                menu.append(item)
                menu.show_all()
                menu.popup_at_pointer(ev)
                win.set_title(name + ":menu")
            return True

        win.connect("key-press-event", key)
        body.connect("button-press-event", button)
        win.show_all()

    create()
    Gtk.main()


class WindowInfo(c.Structure):
    _fields_ = [("id", c.c_uint64), ("parent", c.c_uint64),
                ("width", c.c_int), ("height", c.c_int)]


def library(path):
    lib = bind(path)
    ptr = c.c_void_p
    for name, result, args in [
        ("windows_enable", None, (ptr,)), ("window_release", None, (ptr,)),
        ("window_take", ptr, (ptr, c.POINTER(WindowInfo))),
        ("window_generation", c.c_uint64, (ptr,)),
        ("poll_covered", c.c_int, (ptr,)), ("xdisplay", c.c_char_p, (ptr,)),
        ("xauthority", c.c_char_p, (ptr,)),
    ]:
        fn = getattr(lib, "pb_" + name)
        fn.restype, fn.argtypes = result, args
    return lib


def client(lib, display, runtime, x11):
    env = dict(HOME=runtime, XDG_RUNTIME_DIR=runtime, LANG="C.UTF-8",
               PATH="/usr/bin:/bin", WAYLAND_DISPLAY=lib.pb_socket(display).decode(),
               GTK_CSD="0", NO_AT_BRIDGE="1", GDK_SCALE="1", GDK_BACKEND="wayland",
               GSETTINGS_BACKEND="memory")
    if x11:
        assert lib.pb_xdisplay(display), "build with XWAYLAND=1 to exercise --x11"
        env.update(GDK_BACKEND="x11", DISPLAY=lib.pb_xdisplay(display).decode(),
                   XAUTHORITY=lib.pb_xauthority(display).decode())
    return subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "--fixture"],
                            env=env, cwd=runtime)


def exercise(lib, runtime, x11):
    os.environ.update(XDG_RUNTIME_DIR=runtime, XKB_DEFAULT_LAYOUT="us")
    # EGL and the GPU drivers keep process-wide descriptors after the first
    # GPU display. Count from there, so only per-display leaks fail.
    lib.pb_destroy(lib.pb_create(320, 200))
    fd_count = len(os.listdir("/proc/self/fd"))
    display = lib.pb_create(560, 360)
    assert display
    socket = Path(lib.pb_socket(display).decode())
    lib.pb_windows_enable(display)
    views = {1: display}
    parents = {1: 0}
    initial_size = {}
    states = {}
    active = None
    proc = None

    def title(i):
        return lib.pb_title(views[i]).decode()

    def frame(i, full=False):
        w, h, serial = c.c_int(), c.c_int(), c.c_ulonglong()
        image = lib.pb_frame(views[i], c.byref(w), c.byref(h), c.byref(serial))
        if not image:
            return None
        assert serial.value and w.value > 0 and h.value > 0
        if full:
            return c.string_at(image, w.value * h.value * 4)
        center = image + (w.value * (h.value // 2) + w.value // 2) * 4
        return w.value, h.value, c.string_at(center, 4).hex()

    def wait(test, message):
        end = time.monotonic() + 6
        while time.monotonic() < end:
            for i, handle in views.items():
                poll = lib.pb_poll if i == active else lib.pb_poll_covered
                states[i] = poll(handle)
            # Drain using a live view, including after view one is released.
            if views:
                current = views[next(reversed(views))]
                info = WindowInfo()
                while new := lib.pb_window_take(current, c.byref(info)):
                    assert new not in views.values() and info.id > 1 and info.id not in parents
                    assert info.width > 0 and info.height > 0 and info.parent in (0, *views)
                    views[info.id], parents[info.id] = new, info.parent
                    initial_size[info.id] = (info.width, info.height)
                    states[info.id] = 0
            if test():
                return
            time.sleep(.003)
        raise AssertionError((message, [(i, parents[i], states[i], title(i), frame(i))
                                        for i in views], proc.poll()))

    def focus(i):
        nonlocal active
        if i != active:
            if active is not None:
                lib.pb_focus(views[active], 0)
            active = i
            lib.pb_focus(views[i], 1)

    def key(i, code):
        lib.pb_key(views[i], code, 1)
        lib.pb_key(views[i], code, 0)

    def click(i, button=272):
        lib.pb_motion(views[i], 68., 56.)
        lib.pb_button(views[i], button, 1)
        lib.pb_button(views[i], button, 0)

    def opened_by(i, name, modal=False):
        before = set(views)
        focus(i)
        key(i, 61 if modal else 60)
        wait(lambda: len(views) > len(before), "new view " + name)
        new, = set(views) - before
        assert parents[new] == (i if modal else 0), (name, new, parents)
        focus(new)
        expected = (*initial_size[new], (GREEN if modal else BLUE) + "ff")
        wait(lambda: states[new] == 1 and title(new) == name and frame(new) == expected,
             (name, expected))
        return new

    def close(i):
        nonlocal active
        lib.pb_close(views[i])
        wait(lambda: states[i] == -1, "close " + str(i))
        if active == i:
            active = None
        lib.pb_window_release(views.pop(i))

    try:
        proc = client(lib, display, runtime, x11)
        focus(1)
        wait(lambda: states[1] == 1 and title(1) == "window-1"
             and frame(1) == (560, 360, RED + "ff"), "first window")
        assert len(views) == 1
        original = lib.pb_window_generation(views[1])
        assert original
        b = opened_by(1, "window-2")
        lib.pb_resize(views[1], 563, 329)
        lib.pb_resize(views[b], 407, 263)
        first = (563, 329, RED + "ff")
        second = (407, 263, BLUE + "ff")
        wait(lambda: frame(1) == first and frame(b) == second, "independent resolution and pixels")
        key(1, 30)  # background input must not land on either window
        click(b)
        wait(lambda: title(b) == "window-2:click", "pointer on secondary")
        assert title(1) == "window-1"
        focus(1)
        key(1, 30)
        wait(lambda: title(1) == "window-1:a", "typing in primary")
        focus(b)
        key(b, 48)
        wait(lambda: title(b) == "window-2:b", "typing in secondary")
        assert title(1) == "window-1:a"
        key(b, 62)
        wait(lambda: lib.pb_take_minimize(views[b]), "secondary minimize")
        assert not lib.pb_take_minimize(views[1]) and not lib.pb_take_minimize(views[b])
        print("PASS independent sizes, colors, pointer, keyboard and minimize", flush=True)

        dialog = opened_by(b, "dialog", modal=True)
        assert frame(1) == first and frame(b) == second
        click(dialog)
        wait(lambda: title(dialog) == "dialog:click", "modal input")
        assert title(b) == "window-2:b"
        close(dialog)
        focus(b)
        print("PASS transient modal parent, input and release", flush=True)

        click(b, 273)
        gold = bytes.fromhex(GOLD + "ff")
        wait(lambda: title(b) == "window-2:menu" and gold in frame(b, full=True),
             "popup composited on secondary")
        assert set(views) == {1, b} and gold not in frame(1, full=True)
        key(b, 108)  # Down, Enter activates the popup's single item
        key(b, 28)
        wait(lambda: title(b) == "window-2:selected" and gold not in frame(b, full=True),
             "activate and remove popup")
        assert set(views) == {1, b}
        print("PASS real popup pixels and action stay with the parent", flush=True)

        assert lib.pb_window_generation(views[1]) == original
        if x11:
            focus(1)
            key(1, 64)  # F6: a fixed sign-in window.
            wait(lambda: title(1) == "window-1:sign-in", "fixed sign-in hints")
            lib.pb_resize(views[1], 600, 450)
            wait(lambda: frame(1) == (280, 380, RED + "ff"), "honor fixed sign-in size")
            key(1, 65)  # F7: the same window raises only its minimum.
            wait(lambda: title(1) == "window-1:chat" and frame(1) == (600, 450, RED + "ff"),
                 "recover the requested size with conflicting limits")
            lib.pb_resize(views[1], 360, 390)
            wait(lambda: frame(1) == (420, 408, RED + "ff"), "honor the new minimum")
            lib.pb_resize(views[1], 713, 509)
            wait(lambda: frame(1) == (713, 509, RED + "ff"), "resize above the stale maximum")
            print("PASS fixed sign-in size and resize after conflicting chat hints")
        else:
            focus(1)
            key(1, 63)
            wait(lambda: states[1] == 1 and title(1) == "window-1:remapped"
                 and lib.pb_window_generation(views[1]) not in (0, original),
                 "new capture identity on a reused display")
            print("PASS a remapped toplevel cannot inherit a share", flush=True)
        focus(b)
        close(1)
        assert proc.poll() is None and frame(b) == second
        key(b, 30)
        wait(lambda: title(b) == "window-2:a", "secondary survives primary close")
        for n in range(3, 8):
            extra = opened_by(b, f"window-{n}")
            key(extra, 48)
            wait(lambda: title(extra) == f"window-{n}:b", "sibling typing")
            close(extra)
            focus(b)
            assert title(b) == "window-2:a" and frame(b) == second
        assert set(views) == {b}
        close(b)
        assert proc.wait(timeout=5) == 0
        print("PASS close primary first, five new siblings, last-window exit", flush=True)
    finally:
        if proc and proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=5)
        for handle in views.values():
            lib.pb_window_release(handle)
        lib.pb_destroy(display)

    assert not socket.parent.exists(), "display socket directory leaked"
    assert len(os.listdir("/proc/self/fd")) == fd_count, "display descriptor leaked"
    print("PASS clean teardown", "Xwayland" if x11 else "Wayland", flush=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["--fixture"]:
        fixture()
        sys.exit(0)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", nargs="?", type=Path,
                        default=DEFAULT_LIBRARY)
    parser.add_argument("--x11", action="store_true", help="also run with GTK on Xwayland")
    args = parser.parse_args()
    module = library(args.library)
    for backend in ([False, True] if args.x11 else [False]):
        with tempfile.TemporaryDirectory(prefix="pb-win-") as folder:
            exercise(module, folder, backend)
