#!/usr/bin/env python3
"""Exercise the installed Linux Unreal ABI with real, isolated Wayland clients.

Build it first on the Linux filesystem with bash platform/linux/unreal-backend.sh --build.
This tests the shared library independently of the Unreal player's UI tests.
"""

import ctypes as c
import json
import os
from pathlib import Path
import tempfile
import time


class Pixels(c.Structure):
    _fields_ = [
        ("data", c.c_void_p), ("size", c.c_size_t),
        ("width", c.c_int32), ("height", c.c_int32), ("damage", c.c_int32 * 4),
    ]


def isolate(root, cache):
    for key, subdir in {
        "HOME": "home", "PUFFIN_PROJECT": "empty", "XDG_RUNTIME_DIR": "run",
        "XDG_CONFIG_HOME": "config", "XDG_DATA_HOME": "data",
        "XDG_CACHE_HOME": "cache", "XDG_STATE_HOME": "state",
    }.items():
        (root / subdir).mkdir(mode=0o700)
        os.environ[key] = str(root / subdir)
    for name in ("WAYLAND_DISPLAY", "DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY",
                 "DBUS_SESSION_BUS_ADDRESS", "DBUS_STARTER_ADDRESS", "DBUS_STARTER_BUS_TYPE"):
        os.environ.pop(name, None)
    os.environ.update(
        PUFFIN_COMPOSITOR_LIBRARY=str(cache / "compositor/libpuffin_wayland.so"),
        PUFFIN_WORKSPACE_QA=str(root), GSETTINGS_BACKEND="keyfile", GTK_USE_PORTAL="0",
    )
    os.chdir(root / "home")


def display(pid, binary, runtime):
    # Follow only the launcher's own descendants, including dbus-run-session.
    pending = [pid]
    while pending:
        pid = pending.pop()
        proc = Path("/proc") / str(pid)
        try:
            if (proc / "exe").resolve().name == binary:
                env = dict(kv.split(b"=", 1) for kv in (proc / "environ").read_bytes().split(b"\0")
                           if b"=" in kv)
                path = Path(os.fsdecode(env[b"WAYLAND_DISPLAY"]))
                assert path.is_socket() and path.parent.parent == runtime
                assert path.name == "wayland" and path.parent.name.startswith("puffin-")
                assert env[b"GDK_BACKEND"] == b"wayland" and b"DISPLAY" not in env
                return path
            children = proc / "task" / str(pid) / "children"
            pending.extend(map(int, children.read_text().split()))
        except FileNotFoundError:
            continue
    raise AssertionError(f"Missing private {binary} process")


def exercise(cache, root):
    lib = c.CDLL(str(cache / "libBayServices.so"))
    lib.bay_call.argtypes = [c.c_char_p, c.c_char_p, c.c_int64]
    lib.bay_call.restype = c.c_void_p
    lib.bay_free.argtypes = [c.c_void_p]
    lib.bay_free.restype = None
    lib.bay_frame_v2.argtypes = [c.c_int32]
    lib.bay_frame_v2.restype = Pixels

    def call(op, **args):
        ptr = lib.bay_call(op.encode(), json.dumps(args).encode(), 0)
        assert ptr
        try:
            reply = json.loads(c.string_at(ptr))
        finally:
            lib.bay_free(ptr)
        assert "error" not in reply, (op, reply)
        return reply

    def command(action, slot=0, value=""):
        return call("desktop", command=action, slot=slot, value=value)

    def wait(check):
        end = time.monotonic() + 8
        while time.monotonic() < end:
            result = check()
            if result:
                return result
            command("pump")
            time.sleep(0.004)
        raise TimeoutError("No response from private Wayland client")

    def frame(slot):
        image = lib.bay_frame_v2(slot)
        if not image.data:
            assert image.size == 0
            return None
        x, y, w, h = image.damage
        if w:
            assert 0 <= x < x + w <= image.width and 0 <= y < y + h <= image.height
        else:
            assert (x, y, w, h) == (0, 0, 0, 0)
            w, h = image.width, image.height
        assert image.size == 4 * w * h
        # The next call can invalidate these pixels.
        pixels = c.string_at(image.data, image.size)
        if not image.damage[2]:
            assert any(pixels)
        return image.width, image.height, image.damage[2] == 0

    def info(slot):
        frame(slot)
        return next(item for item in command("info")["monitors"] if item["id"] == slot)

    call("open", root=str(root / "island"), outline=[[0, 0], [1, 0], [0, 1]])
    try:
        command("catalog")
        entries = wait(lambda: command("catalog_poll").get("apps"))
        sockets = set()
        for slot, (kind, binary) in enumerate([("editor", "mousepad"), ("calculator", "galculator")]):
            assert any(app["kind"] == kind for app in entries)
            launch = command("launch", slot, json.dumps({"kind": kind}))
            command("bind", slot, launch["token"])
            assert wait(lambda: frame(slot))[2], "missing full initial texture"
            app = info(slot)
            assert app["state"] == "live" and app["path"] == "Wayland SHM"
            sockets.add(display(app["pid"], binary, root / "run"))
        assert len(sockets) == 2
        command("resize", 0, "1132x685")
        wait(lambda: frame(0) == (1132, 685, True))
        command("focus")
        for code in (1, 11):
            assert call("pointer", slot=0, rect=[code, 210, 145, 0])["sent"]
        for key in "PUFFIN":
            for down in (1, 0):
                assert call("key", slot=0, rect=[ord(key), 0, down, 0])["sent"]
            wait(lambda: frame(0))
        wait(lambda: info(0)["title"].startswith("*"))
        command("suspend")
        assert frame(0) is None
        command("resume")
        assert wait(lambda: frame(0))[2], "resume requires a complete texture"
        command("close", 1)
        wait(lambda: info(1)["state"] == "closed")
        command("shutdown")
        assert not any(path.exists() for path in sockets)
    finally:
        call("close")


if __name__ == "__main__":
    cache = Path.home() / ".cache/puffin/unreal"
    with tempfile.TemporaryDirectory(prefix="puffin-native-", dir="/tmp") as tmp:
        isolate(Path(tmp), cache)
        try:
            exercise(cache, Path(tmp))
        finally:
            os.chdir(cache)
    print("Linux Unreal ABI passed private Mousepad and Galculator launch, input, resize and shutdown.")
