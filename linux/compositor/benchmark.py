#!/usr/bin/python3
"""Time the headless compositor with continuously updating native GTK clients.

This isolates the app → compositor stage. A production frame still needs
a Godot byte-array copy, texture upload and scene presentation.
"""

import argparse
import ctypes as c
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time

from test_wayland import bind


def animate():
    import gi

    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk

    win = Gtk.Window(title="Puffin Bay frame pacing test")
    win.set_default_size(960, 540)
    win.connect("destroy", Gtk.main_quit)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
    win.add(box)
    bars = [Gtk.ProgressBar() for _ in range(8)]
    for bar in bars:
        box.pack_start(bar, True, True, 0)

    def tick(widget, clock):
        t = clock.get_frame_time() / 1e6
        for i, bar in enumerate(bars):
            bar.set_fraction((t * 0.4 + i / 8.) % 1.)
        widget.queue_draw()
        return True

    win.add_tick_callback(tick)
    win.show_all()
    Gtk.main()


def benchmark(lib, count, seconds):
    servers, clients = [], []
    out = c.c_int(), c.c_int(), c.c_ulonglong()
    refs = [c.byref(v) for v in out]

    def poll(d):
        if lib.pb_poll(d) < 0:
            raise RuntimeError("Client or compositor exited")
        if not lib.pb_frame(d, *refs):
            return 0
        return out[2].value

    try:
        for _ in range(count):
            d = lib.pb_create(960, 540)
            if not d:
                raise RuntimeError("Display creation failed")
            servers.append(d)
            lib.pb_focus(d, 1)
            env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(d).decode(),
                       GDK_BACKEND="wayland", NO_AT_BRIDGE="1", GTK_CSD="0",
                       GSETTINGS_BACKEND="memory")
            env.pop("WAYLAND_SOCKET", None)
            env.pop("DISPLAY", None)
            clients.append(subprocess.Popen([sys.executable, __file__, "--animate"], env=env))
        end = time.monotonic() + 10
        while True:
            start_serials = [poll(d) for d in servers]
            if min(start_serials) >= 20:
                break
            if time.monotonic() >= end:
                raise TimeoutError("GTK animation did not start")
            time.sleep(.001)
        start = time.monotonic()
        cpu = time.process_time()
        frames = list(start_serials)
        samples = []
        while time.monotonic() - start < seconds:
            before = time.perf_counter_ns()
            current = [poll(d) for d in servers]
            elapsed = time.perf_counter_ns() - before
            if current != frames:
                samples.append(elapsed / 1e6)
            frames = current
            time.sleep(.001)
        dt = time.monotonic() - start
        print(json.dumps(dict(
            clients=count,
            seconds=round(dt, 2),
            dimensions=[out[0].value, out[1].value],
            fps=[round((b - a) / dt, 2) for a, b in zip(start_serials, frames)],
            host_cpu_percent_of_one_core=round(100 * (time.process_time() - cpu) / dt, 1),
            changed_poll_ms_p50=round(statistics.median(samples), 3),
            changed_poll_ms_p95=round(statistics.quantiles(samples, n=20)[18], 3)
        )), flush=True)
        for d in servers:
            lib.pb_close(d)
        end = time.monotonic() + 1
        while time.monotonic() < end and any(p.poll() is None for p in clients):
            for d in servers:
                lib.pb_poll(d)
            time.sleep(.01)
    finally:
        for d in servers:
            lib.pb_destroy(d)
        for p in clients:
            if p.poll() is None:
                p.terminate()
                p.wait(timeout=3)


if __name__ == "__main__":
    if sys.argv[1:] == ["--animate"]:
        animate()
    else:
        cli = argparse.ArgumentParser(description=__doc__)
        cli.add_argument("library", nargs="?", type=Path,
                         default=Path(__file__).parent / "build/libpuffin_wayland.so")
        cli.add_argument("--counts", nargs="+", type=int, default=[1, 3])
        cli.add_argument("--seconds", type=float, default=4)
        opts = cli.parse_args()
        lib = bind(opts.library)
        with tempfile.TemporaryDirectory() as runtime:
            os.environ["XDG_RUNTIME_DIR"] = runtime
            for n in opts.counts:
                if not 1 <= n <= 10 or opts.seconds < 1:
                    cli.error("Use 1–10 clients and a sample of at least one second")
                benchmark(lib, n, opts.seconds)
