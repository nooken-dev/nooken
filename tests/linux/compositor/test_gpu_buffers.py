#!/usr/bin/python3
"""Check GPU (linux-dmabuf) clients and the Pixman fallback on private displays.

With a usable render node, Chrome runs with GPU compositing and must submit
DMA-BUFs. The test reads back a full frame, then a partial repaint, and
checks that the rest of the image keeps its colour. NOOKEN_RENDER_NODE=none
must give a wl_shm-only display. Without a render node the GPU half is
skipped, unless --require-gpu is given.
"""

import argparse
import ctypes as c
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

DEFAULT_LIBRARY = Path(__file__).resolve().parents[3] / "platform/linux/compositor/build/libnooken_wayland.so"
CHROME = "/usr/bin/google-chrome-stable"
BASE = (50, 120, 148)
PATCH = (162, 75, 25)
PAGE = """<!doctype html><title>Puffin GPU</title>
<style>html,body{margin:0;height:100%;background:rgb(50,120,148)}
#p{position:fixed;left:0;top:0;width:25%;height:25%;background:rgb(162,75,25);display:none}</style>
<div id=p></div>
<script>setTimeout(() => { document.getElementById('p').style.display = 'block';
  document.title = 'Patched' }, 1500)</script>"""


def bind(path):
    lib = c.CDLL(str(path.resolve()))
    vp, i = c.c_void_p, c.c_int
    for name, result, types in [
        ("create", vp, (i, i)), ("destroy", None, (vp,)), ("poll", i, (vp,)),
        ("socket", c.c_char_p, (vp,)), ("focus", None, (vp, i)), ("gpu", i, (vp,)),
        ("title", c.c_char_p, (vp,)),
        ("frame", vp, (vp, c.POINTER(i), c.POINTER(i), c.POINTER(c.c_ulonglong))),
    ]:
        fn = getattr(lib, "pb_" + name)
        fn.restype, fn.argtypes = result, types
    return lib


def gpu_display(lib, node):
    if node is None:
        os.environ.pop("NOOKEN_RENDER_NODE", None)
    else:
        os.environ["NOOKEN_RENDER_NODE"] = node
    d = lib.pb_create(960, 640)
    assert d
    return d, lib.pb_gpu(d) == 1


def pixel(frame, w, x, y):
    return tuple(c.string_at(frame + (y * w + x) * 4, 3))


def near(a, b):
    return all(abs(p - q) <= 3 for p, q in zip(a, b))


def exercise(lib, root, executable=CHROME, render_node=None):
    d, gpu = gpu_display(lib, "none")
    lib.pb_destroy(d)
    assert not gpu, "NOOKEN_RENDER_NODE=none must keep the Pixman display"
    print("PASS NOOKEN_RENDER_NODE=none keeps wl_shm only", flush=True)

    d, gpu = gpu_display(lib, render_node)
    if not gpu:
        lib.pb_destroy(d)
        return False
    lib.pb_focus(d, 1)
    page = root / "gpu.html"
    page.write_text(PAGE)
    log = root / "chrome.log"
    env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(d).decode(), HOME=str(root),
               WAYLAND_DEBUG="client", XDG_CONFIG_HOME=str(root / "config"),
               XDG_CACHE_HOME=str(root / "cache"))
    for key in ("DISPLAY", "WAYLAND_SOCKET", "LIBGL_ALWAYS_SOFTWARE", "NOOKEN_RENDER_NODE"):
        env.pop(key, None)
    command = [executable, "--ozone-platform=wayland", "--no-first-run", "--no-default-browser-check",
               "--disable-background-networking", "--proxy-server=127.0.0.1:9",
               "--user-data-dir=" + str(root / "profile"), "--app=" + page.as_uri()]
    w, h, serial = c.c_int(), c.c_int(), c.c_ulonglong()
    refs = tuple(map(c.byref, (w, h, serial)))
    with log.open("w") as out:
        proc = subprocess.Popen(command, env=env, stdout=out, stderr=out, start_new_session=True)
    try:
        def wait(test, description):
            end = time.monotonic() + 20
            while time.monotonic() < end:
                assert lib.pb_poll(d) >= 0 and proc.poll() is None, "Chrome closed early"
                frame = lib.pb_frame(d, *refs)
                if frame and test(frame):
                    print("PASS", description, (w.value, h.value), flush=True)
                    return
                time.sleep(.005)
            raise AssertionError("timed out waiting for " + description)

        def centre(frame):
            return near(pixel(frame, w.value, w.value // 2, h.value // 2), BASE)

        wait(centre, "GPU-composited Chrome frame read back")
        before = serial.value

        def patched(frame):
            corner = pixel(frame, w.value, w.value // 16, h.value // 16)
            far = pixel(frame, w.value, w.value - 8, h.value - 8)
            return serial.value > before and near(corner, PATCH) and near(far, BASE)

        wait(patched, "partial repaint keeps the undamaged rows")
    finally:
        os.killpg(proc.pid, 15)
        try:
            proc.wait(5)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, 9)
            proc.wait()
        lib.pb_destroy(d)
    text = log.read_text(errors="replace")
    dmabufs = text.count("zwp_linux_buffer_params_v1")
    shm = text.count("wl_shm_pool")
    assert dmabufs, "Chrome did not submit DMA-BUFs"
    print(f"PASS Chrome used linux-dmabuf ({dmabufs} params messages, {shm} wl_shm_pool messages)")
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", nargs="?", type=Path, default=DEFAULT_LIBRARY)
    parser.add_argument("--require-gpu", action="store_true")
    parser.add_argument("--chrome", default=CHROME, help="Chrome executable, including a private QA installation")
    parser.add_argument("--render-node", help="Exercise a specific /dev/dri/renderD* device instead of automatic selection")
    args = parser.parse_args()
    lib = bind(args.library)
    executable = shutil.which(args.chrome)
    if not executable:
        if args.require_gpu:
            sys.exit("FAIL Chrome is required to validate DMA-BUF submission")
        print("SKIP Google Chrome is not installed")
        return
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    with tempfile.TemporaryDirectory(dir=runtime) as root:
        os.environ["XDG_RUNTIME_DIR"] = root
        try:
            ok = exercise(lib, Path(root), str(Path(executable).absolute()), args.render_node)
        finally:
            if runtime:
                os.environ["XDG_RUNTIME_DIR"] = runtime
    if not ok:
        if args.require_gpu:
            sys.exit("FAIL no usable render node")
        print("SKIP no usable render node; GPU half not exercised")


if __name__ == "__main__":
    main()
