#!/usr/bin/python3
"""Run GTK on private X11 displays only. Never send input to the host."""
import ctypes as c
import os
import socket
import struct
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from test_wayland import DEFAULT_LIBRARY, bind


def children():
    return set(Path("/proc/thread-self/children").read_text().split())


def reserve_x11(server):
    def check_registry(registry):
        # wl_display.get_registry followed by wl_display.sync
        callback = registry + 1
        probe.sendall(struct.pack("=6I", 1, (12 << 16) | 1, registry, 1, 12 << 16, callback))
        lib.pb_poll(server)
        done = struct.pack("=II", callback, 12 << 16)  # wl_callback.done
        reply = bytearray()
        while done not in reply:
            chunk = probe.recv(8192)
            assert chunk
            reply.extend(chunk)
        assert b"wl_compositor" in reply and b"xwayland_shell_v1" not in reply

    # Watch an existing Wayland registry while the Xwayland shell is created,
    # then check a fresh registry too. Only Xwayland may see that global.
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as probe:
        probe.settimeout(1)
        probe.connect(lib.pb_socket(server))
        lib.pb_poll(server)
        check_registry(2)
        display = lib.pb_xdisplay(server)
        check_registry(4)
        return display


def frame(server):
    w, h, serial = c.c_int(), c.c_int(), c.c_ulonglong()
    data = lib.pb_frame(server, c.byref(w), c.byref(h), c.byref(serial))
    if not data:
        return None
    assert serial.value > 0
    center = (w.value * (h.value // 2) + w.value // 2) * 4
    assert c.string_at(data + center, 4)[3] == 255
    return w.value, h.value


def exercise(root):
    displays, clients, envs, endpoints = [], [], [], []
    initial_children = children()
    os.environ.update(XDG_RUNTIME_DIR=root, XKB_DEFAULT_LAYOUT="us")
    # EGL and the GPU drivers keep process-wide descriptors after the first
    # GPU display. Count from there, so only per-display leaks fail.
    lib.pb_destroy(lib.pb_create(320, 200))
    initial_fds = len(os.listdir("/proc/self/fd"))

    def wait(predicate, reason):
        deadline = time.monotonic() + 6
        while time.monotonic() < deadline:
            states = [lib.pb_poll(s) for s in displays]
            if predicate(states):
                return
            time.sleep(0.003)
        raise AssertionError((reason, states, [frame(s) for s in displays],
                              [lib.pb_title(s) for s in displays], [p.poll() for p in clients]))

    try:
        assert not lib.pb_xdisplay(None) and not lib.pb_xauthority(None)
        for _ in range(2):
            s = lib.pb_create(460, 280)
            assert s
            displays.append(s)
            assert not lib.pb_xauthority(s)
            display, auth = reserve_x11(s), lib.pb_xauthority(s)
            assert display and auth, "Build with Xwayland support and install Xwayland."
            assert display == lib.pb_xdisplay(s)
            assert display.decode() != os.environ.get("DISPLAY")
            authority = Path(auth.decode())
            assert authority.parent == Path(lib.pb_socket(s).decode()).parent
            assert authority.stat().st_mode & 0o777 == 0o600
            endpoints.append(("/tmp/.X11-unix/X" + display[1:].decode(), authority))
            env = dict(os.environ, DISPLAY=display.decode(), XAUTHORITY=auth.decode(),
                       WAYLAND_DISPLAY=lib.pb_socket(s).decode(), GDK_BACKEND="x11",
                       GTK_CSD="0", GSETTINGS_BACKEND="memory", NO_AT_BRIDGE="1",
                       HOME=root, XDG_CONFIG_HOME=root, XDG_CACHE_HOME=root,
                       DBUS_SESSION_BUS_ADDRESS="disabled:")
            env.pop("WAYLAND_SOCKET", None)
            envs.append(env)
            assert lib.pb_poll(s) == 0
        assert envs[0]["DISPLAY"] != envs[1]["DISPLAY"]
        assert envs[0]["XAUTHORITY"] != envs[1]["XAUTHORITY"]
        assert children() == initial_children, "Xwayland should start only on an X11 connection"
        cmd = [sys.executable, Path(__file__).with_name("test_wayland.py"), "--client"]
        # A generic app can receive both sets of credentials and choose native
        # Wayland. No Xwayland process should be started on that monitor.
        native = lib.pb_create(320, 200)
        displays.append(native)
        assert native and lib.pb_xdisplay(native) and lib.pb_xauthority(native)
        env = dict(envs[0], WAYLAND_DISPLAY=lib.pb_socket(native).decode(), GDK_BACKEND="wayland",
                   DISPLAY=lib.pb_xdisplay(native).decode(), XAUTHORITY=lib.pb_xauthority(native).decode())
        clients.append(subprocess.Popen(cmd, env=env))
        wait(lambda state: state == [0, 0, 1], "Wayland with X11 available")
        assert children() == initial_children | {str(clients[-1].pid)}
        lib.pb_close(native)
        wait(lambda state: state[2] == -1, "Wayland close")
        assert clients.pop().wait(timeout=3) == 0
        lib.pb_destroy(displays.pop())
        for env in envs:
            clients.append(subprocess.Popen(cmd, env=env))
        a, b = displays
        wait(lambda state: state == [1, 1], "X11 map")
        wait(lambda _: frame(a) == frame(b) == (460, 280), "initial size")
        # Even a local process pointed at this display needs the correct monitor's cookie.
        with subprocess.Popen([sys.executable, "-c",
                               "import ctypes as c; f=c.CDLL('libX11.so.6').XOpenDisplay; "
                               "f.restype=c.c_void_p; assert not f(None)"],
                              env=dict(envs[0], XAUTHORITY=envs[1]["XAUTHORITY"]),
                              stderr=subprocess.DEVNULL) as wrong:
            wait(lambda _: wrong.poll() is not None, "wrong authority")
            assert wrong.returncode == 0
        lib.pb_focus(a, 1)
        lib.pb_resize(a, 517, 321)
        wait(lambda _: frame(a) == (517, 321), "X11 resize")
        assert frame(b) == (460, 280)
        lib.pb_motion(a, 250., 72.)
        lib.pb_button(a, 272, 1)
        lib.pb_button(a, 272, 0)
        wait(lambda _: lib.pb_title(a) == b"Clicked", "pointer")
        for key, down in [(42, 1), (30, 1), (30, 0), (42, 0), (48, 1), (48, 0)]:
            lib.pb_key(a, key, down)
        wait(lambda _: lib.pb_title(a) == b"Text:Ab", "shift and typing")
        lib.pb_scroll(a, 0., 15.)
        wait(lambda _: lib.pb_title(a) == b"Scrolled", "wheel")
        wait(lambda _: lib.pb_take_minimize(a) == 1, "minimize")
        assert lib.pb_take_minimize(a) == 0 and lib.pb_title(b) == b"Ready"
        lib.pb_focus(a, 0)
        lib.pb_focus(b, 1)
        lib.pb_motion(b, 220., 72.)
        lib.pb_button(b, 272, 1)
        lib.pb_button(b, 272, 0)
        wait(lambda _: lib.pb_title(b) == b"Clicked", "independent focus")
        lib.pb_close(a)
        lib.pb_close(b)
        wait(lambda state: state == [-1, -1], "WM_DELETE_WINDOW")
        assert all(p.wait(timeout=3) == 0 for p in clients)
    finally:
        for s in displays:
            lib.pb_destroy(s)
        for p in clients:
            if p.poll() is None:
                p.terminate()
                p.wait(timeout=3)
    # Cancelling launch between connect and server-ready also tears down
    # the auth file, child, event sources and the pending WM connection.
    pending = lib.pb_create(320, 200)
    assert pending
    try:
        display = lib.pb_xdisplay(pending)
        name = "/tmp/.X11-unix/X" + display[1:].decode()
        endpoints.append((name, Path(lib.pb_xauthority(pending).decode())))
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
            conn.connect(chr(0) + name)
            lib.pb_poll(pending)
            assert children() != initial_children
    finally:
        lib.pb_destroy(pending)
    assert children() == initial_children, "unreaped Xwayland process"
    assert len(os.listdir("/proc/self/fd")) == initial_fds, "leaked compositor descriptor"
    sockets = Path("/proc/net/unix").read_text().splitlines()
    for name, authority in endpoints:
        assert not authority.exists() and not authority.parent.exists()
        assert not any(line.endswith("@" + name) for line in sockets)
    print("PASS lazy private X11, isolated cookies, frame, resize, pointer, typing, wheel, minimize, close, cleanup")


if __name__ == "__main__":
    lib = bind(Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_LIBRARY)
    for fn in (lib.pb_xdisplay, lib.pb_xauthority):
        fn.argtypes, fn.restype = [c.c_void_p], c.c_char_p
    with tempfile.TemporaryDirectory() as runtime:
        exercise(runtime)
