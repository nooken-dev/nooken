#!/usr/bin/python3
"""Exercise the embedded picker on a disposable bus without opening a display."""

import json
import os
from pathlib import Path
import shlex
import signal
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "bridge/src/desktop/nautilus.py"
SOURCE = SCRIPT.with_name("appearance.py").read_text() + "\n" + SCRIPT.read_text()
PORTAL = "/org/freedesktop/portal/desktop"


def serve():
    """Verify the native D-Bus signature and reply like GNOME Files."""
    from gi.repository import Gio, GLib

    assert not os.getenv("DISPLAY") and not os.getenv("WAYLAND_SOCKET")
    assert os.environ["GDK_BACKEND"] == "wayland"
    assert os.environ["GTK_USE_PORTAL"] == "0"
    args = '<arg type="o"/>' + '<arg type="s"/>' * 3 + '<arg type="a{sv}"/>'
    args += '<arg type="u" direction="out"/><arg type="a{sv}" direction="out"/>'
    xml = '<node><interface name="org.freedesktop.impl.portal.FileChooser">'
    xml += ''.join(f'<method name="{method}">{args}</method>' for method in ("OpenFile", "SaveFile"))
    xml += '</interface><interface name="org.freedesktop.impl.portal.Request">'
    xml += '<method name="Close"/></interface></node>'
    info = Gio.DBusNodeInfo.new_for_xml(xml)
    bus = Gio.bus_get_sync(Gio.BusType.SESSION)
    assert "PUFFIN_APP_THEME" not in os.environ
    preference = bus.call_sync(
        "org.freedesktop.portal.Desktop", PORTAL, "org.freedesktop.portal.Settings",
        "ReadOne", GLib.Variant("(ss)", ("org.freedesktop.appearance", "color-scheme")),
        None, Gio.DBusCallFlags.NO_AUTO_START, 2000)
    assert preference.unpack() == (1,)
    pending = []

    def close(_bus, _sender, _path, _iface, _method, _args, invocation):
        Path("closed").touch()
        invocation.return_value(None)

    def choose(connection, sender, _path, _iface, method, parameters, invocation):
        handle, app, parent, title, opts = parameters.unpack()
        assert handle.startswith(PORTAL + "/request/" + sender[1:].replace(".", "_") + "/")
        assert app and parent == ""
        Path("call").write_text(json.dumps([method, opts]))
        if title in ("hold", "term"):
            pending.append(invocation)
            connection.register_object(handle, info.interfaces[1], close)
            Path("ready").touch()
            if title == "term":
                os.kill(os.getppid(), signal.SIGTERM)
            return
        response = {"cancel": 1, "failed": 2}.get(title, 0)
        uris = ["file:///tmp/blue%20%23%3F%20%E9%9B%AA.zip"]
        if opts.get("multiple"):
            uris.append("file://localhost/tmp/a%2520b")
        if title == "remote":
            uris.append("file://example.invalid/tmp/private")
        if title == "empty":
            uris = []
        if title == "bad-encoding":
            uris = ["file:///tmp/private%FF"]
        if title == "stubborn":
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
        result = {"uris": GLib.Variant("as", uris)}
        if title == "filter":
            result["current_filter"] = GLib.Variant("(sa(us))", opts["filters"][-1])
        if title == "unknown":
            result["current_filter"] = GLib.Variant("(sa(us))", ("Unknown", [(0, "*.other")]))
        invocation.return_value(GLib.Variant("(ua{sv})", (response, result)))

    bus.register_object(PORTAL, info.interfaces[0], choose)
    Gio.bus_own_name_on_connection(bus, os.environ["TEST_SERVICE"], Gio.BusNameOwnerFlags.NONE)
    Path("pid").write_text(str(os.getpid()))
    print("runtime diagnostics must not reach stdout", flush=True)
    GLib.MainLoop().run()


class Picker(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.wrapper = self.root / "fake files"
        self.wrapper.write_text("#!/bin/sh\nexec /usr/bin/python3 -I -B "
                                + shlex.quote(str(Path(__file__).resolve())) + ' "$@"\n')
        self.wrapper.chmod(0o700)
        self.env = {"HOME": tmp.name, "XDG_RUNTIME_DIR": tmp.name,
                    "WAYLAND_DISPLAY": str(self.root / "no-display"), "DISPLAY": ":invalid",
                    "WAYLAND_SOCKET": "9999", "TEST_SERVICE": "org.gnome.Nautilus",
                    "PUFFIN_APP_THEME": "dark",
                    "PATH": "/usr/bin:/bin", "LC_ALL": "C.UTF-8"}

    def start(self):
        self.proc = subprocess.Popen(
            ["/usr/bin/dbus-run-session", "--", "/usr/bin/python3", "-I", "-B",
             "-c", SOURCE, str(self.wrapper)], env=self.env, cwd=self.root,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.addCleanup(self.cleanup_process)

    def cleanup_process(self):
        if self.proc.poll() is None:
            self.proc.stdout.close()
            self.proc.wait(timeout=4)
        for f in self.proc.stdin, self.proc.stdout, self.proc.stderr:
            f.close()

    def request(self, mode, title="", **values):
        self.start()
        data = dict(mode=mode, title=title, folder="/tmp/雪", name="", filters=[])
        data.update(values)
        out, err = self.proc.communicate(json.dumps(data).encode(), timeout=5)
        self.assertEqual(self.proc.returncode, 0, err)
        self.assertNotIn(b"private", err)
        self.assertEqual(len(out.splitlines()), 1)
        if (self.root / "pid").exists():
            self.no_child()
        return json.loads(out)

    def no_child(self):
        pid = int((self.root / "pid").read_text())
        self.assertFalse(Path(f"/proc/{pid}").exists())

    def call(self):
        return json.loads((self.root / "call").read_text())

    def test_open(self):
        reply = self.request("open", "Import 雪", filters=["*.zip ; Portable drive", "*.jpg, *.png ; Pictures"])
        self.assertEqual(reply, {"status": "ok", "paths": ["/tmp/blue #? 雪.zip"]})
        method, opts = self.call()
        self.assertEqual(method, "OpenFile")
        self.assertFalse(opts["directory"] or opts["multiple"])
        self.assertEqual(bytes(opts["current_folder"]), "/tmp/雪\0".encode())
        self.assertEqual(opts["filters"], [["Portable drive", [[0, "*.zip"]]],
                                          ["Pictures", [[0, "*.jpg"], [0, "*.png"]]]])
        self.assertEqual(opts["current_filter"], opts["filters"][0])

    def test_multiple(self):
        self.env["TEST_SERVICE"] += ".Devel"
        reply = self.request("multiple")
        self.assertTrue(self.call()[1]["multiple"])
        self.assertEqual(reply, {"status": "ok", "paths": ["/tmp/blue #? 雪.zip", "/tmp/a%20b"]})

    def test_folder(self):
        self.request("folder", filters=["*.zip"])
        _, opts = self.call()
        self.assertTrue(opts["directory"])
        self.assertNotIn("filters", opts)

    def test_save(self):
        self.request("save", name="A B.zip")
        method, opts = self.call()
        self.assertEqual(method, "SaveFile")
        self.assertEqual(opts["current_name"], "A B.zip")

    def test_filter_index(self):
        result = self.request("save", "filter", filters=["*.txt ; Text", "", " ; Audio ; audio/*"])
        self.assertEqual(result["current_filter"], 2)

    def test_unknown_filter(self):
        result = self.request("open", "unknown", filters=["*.txt ; Text"])
        self.assertNotIn("current_filter", result)
        self.assertEqual(result["status"], "ok")

    def test_ambiguous_filter(self):
        result = self.request("open", "filter", filters=["*.txt ; Text", "*.txt ; Text"])
        self.assertNotIn("current_filter", result)

    def test_reject_remote(self):
        self.assertEqual(self.request("multiple", "remote")["status"], "error")

    def test_cancel(self):
        self.assertEqual(self.request("open", "cancel"), {"status": "cancelled"})

    def test_signal(self):
        self.assertEqual(self.request("open", "term"), {"status": "cancelled"})
        self.assertTrue((self.root / "closed").exists())

    def wait_for_request(self):
        self.start()
        self.proc.stdin.write(b'{"mode":"open","folder":"/tmp","title":"hold"}')
        self.proc.stdin.close()
        deadline = time.monotonic() + 5
        while not (self.root / "ready").exists():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(.01)

    def test_pipe_lost(self):
        self.wait_for_request()
        self.proc.stdout.close()
        self.proc.wait(timeout=4)
        self.assertTrue((self.root / "closed").exists())
        self.no_child()

    def test_launcher_lost(self):
        self.wait_for_request()
        self.proc.terminate()
        self.proc.wait(timeout=4)
        deadline = time.monotonic() + 4
        pid = int((self.root / "pid").read_text())
        while Path(f"/proc/{pid}").exists():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(.01)

    def test_bad_encoding(self):
        self.assertEqual(self.request("open", "bad-encoding")["status"], "error")

    def test_stubborn_service(self):
        self.assertEqual(self.request("save", "stubborn")["status"], "ok")

    def test_no_display(self):
        self.env.pop("WAYLAND_DISPLAY")
        self.assertEqual(self.request("open")["status"], "error")
        self.assertFalse((self.root / "pid").exists())

    def test_debug_tracing(self):
        self.env["G_DBUS_DEBUG"] = "message"
        self.assertEqual(self.request("open")["status"], "ok")

    def test_empty_input(self):
        self.start()
        out, _ = self.proc.communicate(b"", timeout=4)
        self.assertEqual(json.loads(out), {"status": "cancelled"})
        self.assertFalse((self.root / "pid").exists())

    def test_invalid_name(self):
        reply = self.request("save", name="../private")
        self.assertEqual(reply["status"], "error")
        self.assertNotIn("private", reply["error"])
        self.assertFalse((self.root / "pid").exists())

    def test_empty(self):
        self.assertEqual(self.request("open", "empty")["status"], "error")

    def test_failure(self):
        self.assertEqual(self.request("open", "failed")["status"], "error")


if __name__ == "__main__":
    if sys.argv[1:] == ["--gapplication-service"]:
        serve()
    else:
        unittest.main()
