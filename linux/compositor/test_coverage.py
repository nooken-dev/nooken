#!/usr/bin/python3
"""Check visible ↔ fully covered pacing on an isolated animated GTK client."""

import ctypes as c
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from test_wayland import bind


def check(lib, refresh=160):
    # Drive the display at a fixed game cadence. A sleep after every paint
    # would hide the headless backend's delay from the end of each commit.
    os.environ["PUFFIN_APP_HZ"] = str(refresh)
    server = lib.pb_create(960, 540)
    assert server
    args = c.c_int(), c.c_int(), c.c_ulonglong()
    refs = [c.byref(v) for v in args]

    def serial():
        return args[2].value if lib.pb_frame(server, *refs) else 0

    def sample(hidden, seconds, poll_hz=refresh):
        poll = lib.pb_poll_covered if hidden else lib.pb_poll
        before = serial()
        start = time.perf_counter()
        cpu = time.process_time()
        for tick in range(1, round(seconds * poll_hz) + 1):
            assert poll(server) == 1, "Lost mapped GTK client"
            time.sleep(max(0, start + tick / poll_hz - time.perf_counter()))
        elapsed = time.perf_counter() - start
        fps = (serial() - before) / elapsed
        usage = (time.process_time() - cpu) / elapsed * 100
        print(f"{refresh} Hz at {poll_hz} polls/s, {'covered' if hidden else 'visible'}: "
              f"{fps:.1f} frames/s, {usage:.1f}% of one compositor core", flush=True)
        return fps

    app = None
    try:
        env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(server).decode(),
                   GDK_BACKEND="wayland", NO_AT_BRIDGE="1", GTK_CSD="0",
                   GSETTINGS_BACKEND="memory")
        env.pop("DISPLAY", None)
        env.pop("WAYLAND_SOCKET", None)
        lib.pb_focus(server, 1)
        script = Path(__file__).with_name("benchmark.py")
        app = subprocess.Popen([sys.executable, "-B", script, "--animate"], env=env)
        deadline = time.monotonic() + 8
        while serial() < 12:
            assert lib.pb_poll(server) >= 0
            assert app.poll() is None and time.monotonic() < deadline
            time.sleep(.002)
        before = sample(False, 2)
        lib.pb_focus(server, 0)
        hidden = sample(True, 2)
        lib.pb_focus(server, 1)
        after = sample(False, 2)
        # Avoid fragile hardware-specific FPS targets. An undriven one-shot
        # timer would stall completely until the next external damage event.
        assert 2 < hidden <= 11, hidden
        assert min(before, after) > hidden * 2, (before, hidden, after)
        if refresh == 60:
            # On a 60 Hz virtual monitor a slightly faster game must not
            # force every other tick to miss (68 draws/s used to give 34).
            faster = sample(False, 2, 68)
            assert min(before, after) * .8 < faster <= 62, (before, after, faster)
        lib.pb_close(server)
        deadline = time.monotonic() + 3
        while app.poll() is None:
            lib.pb_poll_covered(server)
            assert time.monotonic() < deadline, "Close during coverage stalled"
            time.sleep(.004)
        assert app.returncode == 0
    finally:
        lib.pb_destroy(server)
        if app and app.poll() is None:
            app.terminate()
            app.wait(timeout=3)


if __name__ == "__main__":
    library = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "build/libpuffin_wayland.so"
    lib = bind(library)
    lib.pb_poll_covered.restype = c.c_int
    lib.pb_poll_covered.argtypes = [c.c_void_p]
    with tempfile.TemporaryDirectory() as runtime:
        os.environ.update(XDG_RUNTIME_DIR=runtime, HOME=runtime, XDG_CACHE_HOME=runtime,
                          XDG_CONFIG_HOME=runtime, XDG_DATA_HOME=runtime)
        os.environ.pop("DBUS_SESSION_BUS_ADDRESS", None)
        check(lib)
        check(lib, 60)
