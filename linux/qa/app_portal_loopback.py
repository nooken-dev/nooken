#!/usr/bin/python3
"""Private D-Bus browser loopback. The Wayland endpoint never serves a GUI."""

import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "bridge/src/desktop/app_portal.py"
SOURCE = SCRIPT.with_name("appearance.py").read_text() + "\n" + SCRIPT.read_text()
NAME = "org.freedesktop.portal.Desktop"
ROOT = "/org/freedesktop/portal/desktop"
CHOOSER = "org.freedesktop.portal.FileChooser"
REQUEST = "org.freedesktop.portal.Request"
SETTINGS = "org.freedesktop.portal.Settings"


def connect():
    from gi.repository import Gio
    flags = Gio.DBusConnectionFlags
    return Gio.DBusConnection.new_for_address_sync(
        os.environ["DBUS_SESSION_BUS_ADDRESS"], flags.AUTHENTICATION_CLIENT | flags.MESSAGE_BUS_CONNECTION)


def hold_name():
    from gi.repository import GLib, Gio
    owner = connect()
    owner.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                    "RequestName", GLib.Variant("(su)", (NAME, 4)), None, Gio.DBusCallFlags.NONE, 2000)
    return subprocess.call(sys.argv[2:])


def browser(scenario):
    from gi.repository import GLib, Gio
    assert sys.argv[3:] == ["--profile=example path", "about:blank"]
    assert os.environ["GDK_BACKEND"] == "wayland"
    assert all(key not in os.environ for key in ("DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"))
    assert not sys.stdin.buffer.read(1)
    print("browser output is private", flush=True)
    print("browser diagnostics are private", file=sys.stderr)
    Path("pid").write_text(str(os.getpid()))
    if scenario == "fallback":
        assert "PUFFIN_APP_THEME" not in os.environ
        assert os.environ.get("GTK_THEME") == "Adwaita:dark"
        assert os.environ["GTK_USE_PORTAL"] == "0"
        assert os.environ["NO_CHROME_XDG_PORTAL_FILE_DIALOG"] == "1"
        return
    assert os.environ["GTK_USE_PORTAL"] == "1"
    assert "NO_CHROME_XDG_PORTAL_FILE_DIALOG" not in os.environ

    conn = connect()
    flags = Gio.DBusCallFlags.NO_AUTO_START

    def call(interface, method, params, path=ROOT, bus=conn):
        return bus.call_sync(NAME, path, interface, method, params, None, flags, 3000).unpack()

    version = call("org.freedesktop.DBus.Properties", "Get", GLib.Variant("(ss)", (CHOOSER, "version")))
    assert version == (4,)
    assert "PUFFIN_APP_THEME" not in os.environ
    appearance = "org.freedesktop.appearance"
    desktop = "org.gnome.desktop.interface"
    scheme = "color-scheme"
    all_values, = call(SETTINGS, "ReadAll", GLib.Variant("(as)", ([],)))
    assert all_values[appearance][scheme] == (1 if scenario == "theme" else 0)
    replies = {}

    def response(_conn, _sender, path, _iface, _signal, value):
        replies[path.rsplit("/", 1)[1]] = value.unpack()

    conn.signal_subscribe(None, REQUEST, "Response", None, None, Gio.DBusSignalFlags.NONE, response)

    def choose(token, method="OpenFile", bus=conn, title="Import 雪", **opts):
        options = {"handle_token": GLib.Variant("s", token)}
        options.update(opts)
        params = GLib.Variant("(ssa{sv})", ("wayland:parent", title, options))
        path, = call(CHOOSER, method, params, bus=bus)
        unique = bus.get_unique_name()[1:].replace(".", "_")
        assert path == f"{ROOT}/request/{unique}/{token}"
        return path

    def wait(token):
        deadline = time.monotonic() + 6
        ctx = GLib.MainContext.default()
        while token not in replies:
            assert time.monotonic() < deadline
            ctx.iteration(False)
            time.sleep(.002)
        return replies.pop(token)

    if scenario == "theme":
        props = "org.freedesktop.DBus.Properties"
        assert call(props, "Get", GLib.Variant("(ss)", (SETTINGS, "version"))) == (2,)
        query = GLib.Variant("(ss)", (appearance, scheme))
        for method, kind in (("Read", "v"), ("ReadOne", "u")):
            value = conn.call_sync(NAME, ROOT, SETTINGS, method, query, None, flags, 3000)
            assert value.get_child_value(0).get_variant().get_type_string() == kind
            assert value.unpack() == (1,)
        for pattern in (["org.gnome.*"], [desktop]):
            values, = call(SETTINGS, "ReadAll", GLib.Variant("(as)", (pattern,)))
            assert values == {desktop: {
                scheme: "prefer-dark", "gtk-theme": "Adwaita-dark",
                "font-antialiasing": "grayscale", "font-hinting": "slight",
                "text-scaling-factor": 1.0,
            }}
        assert call(SETTINGS, "ReadAll", GLib.Variant("(as)", (["unknown"],))) == ({},)
        try:
            call(SETTINGS, "ReadOne", GLib.Variant("(ss)", (appearance, "unknown")))
        except GLib.Error as exc:
            assert "NotFound" in str(exc)
        else:
            raise AssertionError
        changes = []
        conn.signal_subscribe(None, SETTINGS, "SettingChanged", ROOT, appearance,
                              Gio.DBusSignalFlags.NONE, lambda *args: changes.append(args[5].unpack()))
        for token, target in (("light", 2), ("system", 0)):
            choose(token)
            assert wait(token) == (1, {})
            assert changes == [(appearance, scheme, target)]
            changes.clear()
            assert call(SETTINGS, "ReadOne", query) == (target,)
            for key, expected in (("font-antialiasing", "grayscale"), ("font-hinting", "slight"),
                                  ("text-scaling-factor", 1.0)):
                pref = GLib.Variant("(ss)", (desktop, key))
                assert call(SETTINGS, "ReadOne", pref) == (expected,)
        return
    if scenario == "eof":
        choose("still_open")
        time.sleep(10)
        raise AssertionError
    if scenario == "peer":
        try:
            choose("wrong_session")
        except GLib.Error as exc:
            assert "AccessDenied" in str(exc)
            return
        raise AssertionError
    if scenario == "identity":
        assert subprocess.call([*sys.orig_argv[:3], __file__, "--browser", "peer", *sys.argv[3:]],
                               start_new_session=True) == 0
        return
    if scenario == "close":
        first = choose("first")
        other = connect()
        try:
            call(REQUEST, "Close", None, first, other)
        except GLib.Error as exc:
            assert "AccessDenied" in str(exc)
        else:
            raise AssertionError
        choose("busy")
        assert wait("busy") == (1, {})
        call(REQUEST, "Close", None, first)
        choose("next")
        assert wait("next") == (0, {"uris": ["file:///tmp/selected"]})
        assert "first" not in replies
        choose("orphan", bus=other)
        other.close_sync()
        choose("final")
        assert wait("final") == (1, {})
        return
    if scenario == "large":
        try:
            choose("large", title="a" * 65536)
        except GLib.Error as exc:
            assert "InvalidArgument" in str(exc)
        else:
            raise AssertionError
        choose("partial", title="b" * 64000)
        assert wait("partial") == (1, {})
        return
    if scenario == "bad":
        for token in ("relative", "oversize", "broken", "wrong_count"):
            choose(token)
            assert wait(token) == (2, {})
        choose("recovery")
        assert wait("recovery") == (0, {"uris": ["file:///tmp/recovered"]})
        return
    pictures = ("Pictures", [(0, "*.png"), (0, "*.jpg")])
    audio = ("Audio", [(1, "audio/*")])
    if scenario == "filters":
        mixed = ("Photos; videos", [(1, "video/*"), (0, "*.png")])
        partial = ("Documents", [(0, "*.pdf"), (0, "*.a,b")])
        for i in range(6):
            token = f"filter_{i}"
            choose(token, "SaveFile", filters=GLib.Variant("a(sa(us))", [mixed, pictures, partial]),
                   current_filter=GLib.Variant("(sa(us))", pictures))
            result = {"uris": ["file:///tmp/photo.png"]}
            if i < 2:
                result["current_filter"] = [pictures, mixed][i]
            assert wait(token) == (0, result)
        return
    choose("open", filters=GLib.Variant("a(sa(us))", [audio, pictures]),
           current_filter=GLib.Variant("(sa(us))", pictures),
           current_folder=GLib.Variant("ay", "/tmp/雪\0".encode()))
    assert wait("open") == (0, {"uris": ["file:///tmp/blue%20%23%3F%20%E9%9B%AA.zip"]})
    choose("multiple", multiple=GLib.Variant("b", True))
    assert wait("multiple") == (0, {"uris": ["file:///a", "file:///b%2520"]})
    choose("folder", directory=GLib.Variant("b", True))
    assert wait("folder") == (1, {})
    choose("save", "SaveFile", current_name=GLib.Variant("s", "Report 1.zip"))
    assert wait("save") == (2, {})
    choose("current", "SaveFile", current_file=GLib.Variant("ay", b"/tmp/report.zip\0"))
    assert wait("current") == (0, {"uris": ["file:///tmp/report.zip"]})


class AppPortal(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        endpoint = self.root / "puffin-aB123x/wayland"
        endpoint.parent.mkdir(mode=0o700)
        sock = socket.socket(socket.AF_UNIX)
        self.addCleanup(sock.close)
        sock.bind(str(endpoint))
        self.env = dict(HOME=tmp.name, XDG_RUNTIME_DIR=tmp.name, PATH="/usr/bin:/bin",
                        LC_ALL="C.UTF-8", G_DBUS_DEBUG="message", DISPLAY=":invalid",
                        WAYLAND_SOCKET="999", WAYLAND_DISPLAY=str(endpoint), XAUTHORITY="unset",
                        NO_CHROME_XDG_PORTAL_FILE_DIALOG="1")
        self.python = ["/usr/bin/python3", "-I", "-B"]

    def start(self, scenario, collision=False, no_gio=False):
        if scenario == "fallback":
            self.env["PUFFIN_APP_THEME"] = "dark"
        helper = [*self.python, "-c", SOURCE, *self.python, str(Path(__file__).resolve()),
                  "--browser", scenario, "--profile=example path", "about:blank"]
        if no_gio:
            helper.insert(1, "-S")  # Only the supervisor loses site-packages.
        if collision:
            self.env.pop("G_DBUS_DEBUG")
            helper = [*self.python, str(Path(__file__).resolve()), "--hold-name", *helper]
        self.proc = subprocess.Popen(["/usr/bin/dbus-run-session", "--", *helper],
                                     env=self.env, cwd=self.root, stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
        self.addCleanup(self.close)

    def close(self):
        self.proc.stdin.close()
        self.proc.wait(timeout=5)
        self.proc.stdout.close()
        self.proc.stderr.close()

    def read(self):
        self.assertTrue(select.select([self.proc.stdout], [], [], 6)[0], "Missing request")
        raw = self.proc.stdout.readline()
        self.assertTrue(raw, "Unexpected EOF")
        self.assertLessEqual(len(raw), 65536)
        return json.loads(raw)

    def write(self, number, status, paths=None, **options):
        self.proc.stdin.write((json.dumps(dict(id=number, status=status, paths=paths, **options)) + "\n").encode())

    def finished(self):
        self.assertEqual(self.proc.wait(timeout=5), 0)
        self.assertEqual(self.proc.stderr.read(), b"")
        self.assertEqual(self.proc.stdout.read(), b"")
        self.assertFalse(Path("/proc", (self.root / "pid").read_text()).exists())

    def test_dialogs(self):
        self.start("dialogs")
        self.assertEqual(self.read(), {"id": 1, "mode": "open", "title": "Import 雪",
                                      "folder": "/tmp/雪", "name": "",
                                      "filters": ["*.png, *.jpg ; Pictures", " ; Audio ; audio/*"]})
        self.write(1, "ok", ["/tmp/blue #? 雪.zip"])
        self.assertEqual(self.read()["mode"], "multiple")
        self.write(2, "ok", ["/a", "/b%20"])
        self.assertEqual(self.read()["mode"], "folder")
        self.write(3, "cancelled")
        save = self.read()
        self.assertEqual((save["mode"], save["name"]), ("save", "Report 1.zip"))
        self.write(4, "error")
        current = self.read()
        self.assertEqual((current["folder"], current["name"]), ("/tmp", "report.zip"))
        self.write(5, "ok", ["/tmp/report.zip"])
        self.finished()

    def test_live_appearance_during_dialog(self):
        self.env["PUFFIN_APP_THEME"] = "dark"
        self.start("theme")
        for name in ("light", "system"):
            request = self.read()
            for value in ("bogus", name, name):
                self.proc.stdin.write((json.dumps({"theme": value}) + "\n").encode())
            self.write(request["id"], "cancelled")
        self.finished()

    def test_filter_round_trip(self):
        self.start("filters")
        for choice in (0, 1, 2, -1, 3, True):
            request = self.read()
            self.assertEqual(request["filters"], ["*.png, *.jpg ; Pictures",
                                                   "*.png ; Photos  videos ; video/*",
                                                   "*.pdf ; Documents"])
            self.write(request["id"], "ok", ["/tmp/photo.png"], current_filter=choice)
        self.finished()

    def test_close_and_overlap(self):
        self.start("close")
        self.assertEqual(self.read()["id"], 1)
        self.assertEqual(self.read(), {"id": 1, "cancelled": True})
        self.assertEqual(self.read()["id"], 2)
        self.write(1, "ok", ["/tmp/stale"])
        self.write(2, "ok", ["/tmp/selected"])
        self.assertEqual(self.read()["id"], 3)
        self.assertEqual(self.read(), {"id": 3, "cancelled": True})
        self.assertEqual(self.read()["id"], 4)
        self.write(4, "cancelled")
        self.finished()

    def test_missing_gio(self):
        self.start("fallback", no_gio=True)
        self.finished()

    def test_display_isolation(self):
        self.env["WAYLAND_DISPLAY"] = str(self.root / "wayland-0")
        self.start("dialogs")
        self.assertNotEqual(self.proc.wait(timeout=3), 0)
        self.assertFalse((self.root / "pid").exists())

    def test_request_bounds_and_partial_writes(self):
        self.start("large")
        request = self.read()
        self.assertEqual(len(request["title"]), 64000)
        self.write(request["id"], "cancelled")
        self.finished()

    def test_bad_replies(self):
        self.start("bad")
        self.write(self.read()["id"], "ok", ["relative"])
        self.read()
        self.proc.stdin.write(b"x" * (1024 * 1024 + 1) + b"\n")
        self.read()
        self.proc.stdin.write(b"not JSON\n")
        self.write(self.read()["id"], "ok", ["/a", "/b"])
        self.write(self.read()["id"], "ok", ["/tmp/recovered"])
        self.finished()

    def test_shutdown(self):
        self.start("eof")
        self.assertEqual(self.read()["id"], 1)
        self.proc.stdin.close()
        self.assertEqual(self.read(), {"id": 1, "cancelled": True})
        self.finished()

    def test_reader_dropped(self):
        self.start("eof")
        self.assertEqual(self.read()["id"], 1)
        self.proc.stdout.close()
        self.assertEqual(self.proc.wait(timeout=4), 0)
        self.assertFalse(Path("/proc", (self.root / "pid").read_text()).exists())

    def test_launcher_lost(self):
        self.start("eof")
        self.assertEqual(self.read()["id"], 1)
        self.proc.terminate()
        self.proc.wait(timeout=4)
        pid = (self.root / "pid").read_text()
        deadline = time.monotonic() + 4
        while Path("/proc", pid).exists():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(.01)

    def test_busy_name(self):
        self.start("fallback", collision=True)
        self.finished()

    def test_other_session(self):
        self.start("identity")
        self.finished()


if __name__ == "__main__":
    if sys.argv[1:2] == ["--browser"]:
        browser(sys.argv[2])
    elif sys.argv[1:2] == ["--hold-name"]:
        sys.exit(hold_name())
    else:
        unittest.main()
