#!/usr/bin/python3
"""Private D-Bus browser loopback. The Wayland endpoint never serves a GUI.

Run with NOOKEN_SHARE_HELPER=/path/to/nooken-share to test a custom build.
"""

import json
import os
from pathlib import Path
import select
import shlex
import socket
import subprocess
import sys
import tempfile
import time
import unittest

LINUX = Path(__file__).resolve().parents[2] / "platform/linux"
SCRIPT = LINUX / "bridge/scripts/desktop/portal/app_portal.py"
SOURCE = "\n".join(SCRIPT.with_name(name).read_text()
                   for name in ("appearance.py", "screencast.py", "chrome_tabs.py",
                                "firefox_site.py", "secret_service.py", "app_portal.py"))
SHARE_HELPER = Path(os.environ.get("NOOKEN_SHARE_HELPER",
                                   LINUX / "compositor/build/nooken-share")).resolve()
NAME = "org.freedesktop.portal.Desktop"
ROOT = "/org/freedesktop/portal/desktop"
CHOOSER = "org.freedesktop.portal.FileChooser"
REQUEST = "org.freedesktop.portal.Request"
SETTINGS = "org.freedesktop.portal.Settings"
CAST = "org.freedesktop.portal.ScreenCast"
SESSION = "org.freedesktop.portal.Session"
NOISY_SERVICE = "org.example.NookenNoisyService"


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


def noisy_service():
    from gi.repository import GLib, Gio
    print("Activated service stdout", flush=True)
    print("Activated service stderr", file=sys.stderr, flush=True)
    conn = connect()
    loop = GLib.MainLoop()
    conn.connect("closed", lambda *_: loop.quit())
    conn.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                   "RequestName", GLib.Variant("(su)", (NOISY_SERVICE, 4)), None,
                   Gio.DBusCallFlags.NONE, 2000)
    loop.run()


def screencast(scenario, conn, call, choose, wait, replies):
    from gi.repository import GLib, Gio
    assert "NOOKEN_SHARE_HELPER" not in os.environ
    try:
        props, = call("org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", (CAST,)))
    except GLib.Error:
        assert scenario == "cast_disabled"
        return
    assert scenario != "cast_disabled"
    assert props == {"version": 4, "AvailableSourceTypes": 3, "AvailableCursorModes": 1}
    other = connect()

    def denied(interface, method, params, path=ROOT, bus=other):
        try:
            call(interface, method, params, path, bus)
        except GLib.Error as exc:
            assert "AccessDenied" in str(exc)
            return
        raise AssertionError("Unauthorized screen sharing request succeeded")

    def options(token):
        return {"handle_token": GLib.Variant("s", token)}

    def create(token):
        opts = options("create")
        opts["session_handle_token"] = GLib.Variant("s", token)
        call(CAST, "CreateSession", GLib.Variant("(a{sv})", (opts,)))
        code, result = wait("create")
        session = result["session_handle"]
        assert code == 0 and session.endswith("/" + token)
        return session

    def begin(token, types=2, restore=None, *, start=True):
        session = create(token)
        denied(SESSION, "Close", None, session)
        denied(CAST, "OpenPipeWireRemote", GLib.Variant("(oa{sv})", (session, {})), bus=conn)
        opts = dict(options("select"), types=GLib.Variant("u", types), persist_mode=GLib.Variant("u", 1))
        if restore:
            opts["restore_token"] = GLib.Variant("s", restore)
        call(CAST, "SelectSources", GLib.Variant("(oa{sv})", (session, opts)))
        assert wait("select") == (0, {})
        if not start:
            return session, None
        path, = call(CAST, "Start", GLib.Variant("(osa{sv})", (session, "", options(token))))
        return session, path

    if scenario == "cast_consent":
        begin("cancel", types=3)
        assert wait("cancel") == (1, {})
        _, request = begin("withdraw")
        choose("busy")
        assert wait("busy") == (1, {})
        denied(REQUEST, "Close", None, request)
        call(REQUEST, "Close", None, request)
        for token in ("wrong_type", "bad_secret", "bad_size"):
            begin(token)
            assert wait(token) == (2, {})
        assert "withdraw" not in replies
        return

    # Reproduce Chromium's preview -> Share -> fresh capture session.
    kind = 1 if scenario == "cast_probe" else 2
    restore = None
    for token in ("preview", "capture", "replay"):
        if scenario == "cast_probe" and token == "capture":
            # Chrome can close one restore session before calling Start on the next.
            probe, _ = begin("probe", types=kind, restore=restore, start=False)
            call(SESSION, "Close", None, probe)
        if scenario == "cast_overlap" and token == "capture":
            probe = create("probe")
        session, _ = begin(token, types=kind, restore=restore)
        code, result = wait(token)
        if token == "replay" or (token == "capture" and scenario == "cast_revoke"):
            assert code == 1
            return
        assert code == 0
        (node, source), = result["streams"]
        assert node > 0 and source == {"source_type": kind, "size": (640, 360)}
        args = GLib.Variant("(oa{sv})", (session, {}))
        denied(CAST, "OpenPipeWireRemote", args)
        handle, fds = conn.call_with_unix_fd_list_sync(
            NAME, ROOT, CAST, "OpenPipeWireRemote", args, None, Gio.DBusCallFlags.NO_AUTO_START,
            3000, None, None)
        with socket.socket(fileno=fds.get(handle.unpack()[0])) as remote:
            name = remote.getpeername()
            assert name.startswith("/tmp/nooken-cast-") and not os.path.exists(name)
            denied(CAST, "OpenPipeWireRemote", args, bus=conn)
            if token == "preview":
                restore = result["restore_token"]
                assert restore and result["persist_mode"] == 1
                if scenario != "cast_revoke":
                    Path("preview").touch()
                if scenario in ("cast_stream", "cast_probe", "cast_overlap"):
                    deadline = time.monotonic() + 4
                    while not Path("close_preview").exists():
                        assert time.monotonic() < deadline
                        time.sleep(.002)
                if scenario != "cast_abandon":
                    call(SESSION, "Close", None, session)
            else:
                if scenario == "cast_overlap":
                    call(SESSION, "Close", None, probe)
                    begin("busy", types=kind)
                    assert wait("busy") == (1, {})
                assert "restore_token" not in result
                Path("streaming").touch()
            assert select.select([remote], [], [], 4)[0]
            assert remote.recv(1) == b""
        if scenario == "cast_abandon":
            return
        if scenario == "cast_revoke":
            # Wait for the launcher's cancellation to reach the portal before
            # asking to restore, without relying on sleep or scheduling order.
            choose("barrier")
            assert wait("barrier") == (1, {})


def playback(conn, foreign, sandbox=False):
    from gi.repository import Gio, GLib
    root = "org.mpris.MediaPlayer2"
    player = root + ".Player"
    path = "/org/mpris/MediaPlayer2"
    loop = GLib.MainLoop()
    xml = Gio.DBusNodeInfo.new_for_xml(f"""<node>
        <interface name="{root}">
          <property name="CanRaise" type="b" access="read"/><method name="Raise"/>
        </interface>
        <interface name="{player}">
          <property name="PlaybackStatus" type="s" access="read"/>
          <property name="Position" type="x" access="read"/>
          <property name="CanPlay" type="b" access="read"/>
          <property name="CanPause" type="b" access="read"/>
          <property name="CanControl" type="b" access="read"/>
          <property name="Metadata" type="a{{sv}}" access="read"/>
          <method name="Pause"/><method name="Play"/>
        </interface>
    </node>""")
    status = "Playing"
    actions = []
    source = "https://private.invalid"
    if sandbox:
        from runpy import run_path
        video_id = run_path(str(SCRIPT.with_name("firefox_site.py")))["SANDBOX_VIDEO_ID"]
        source = "https://www.youtube.com/watch?v=" + video_id

    def prop(_bus, _sender, _path, _iface, name):
        if name == "PlaybackStatus":
            return GLib.Variant("s", status)
        if name == "Position":
            return GLib.Variant("x", 6_500_000)
        if name == "Metadata":
            title = "Wrong session" if foreign else "Cove\n  radio" if status == "Playing" else "/private/clip"
            return GLib.Variant("a{sv}", {"xesam:title": GLib.Variant("s", title),
                                           "xesam:url": GLib.Variant("s", source)})
        return GLib.Variant("b", True)

    def called(_bus, _sender, _path, _iface, method, _args, invocation):
        nonlocal status
        actions.append(method)
        invocation.return_value(None)
        status = {"Pause": "Paused", "Play": "Playing", "Raise": "Stopped"}[method]
        changes = {k: prop(None, None, None, None, k) for k in ("PlaybackStatus", "Metadata")}
        conn.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                         GLib.Variant("(sa{sv}as)", (player, changes, [])))
        if status == "Stopped":
            GLib.timeout_add(100, loop.quit)

    for interface in (root, player):
        conn.register_object(path, xml.lookup_interface(interface), called, prop)
    service = root + (".firefox.test" if sandbox else ".Test")
    conn.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                   "RequestName", GLib.Variant("(su)", (service, 4)), None, Gio.DBusCallFlags.NONE, 2000)
    GLib.timeout_add(250 if foreign else 5000, loop.quit)
    loop.run()
    assert actions == ([] if foreign else ["Pause", "Play", "Raise"])


def firefox_accessibility(conn):
    from gi.repository import Gio, GLib
    from runpy import run_path

    accessible = "org.a11y.atspi.Accessible"
    component = "org.a11y.atspi.Component"
    document = "org.a11y.atspi.Document"
    collection = "org.a11y.atspi.Collection"
    xml = Gio.DBusNodeInfo.new_for_xml(f"""<node>
        <interface name="{accessible}">
          <property name="Name" type="s" access="read"/>
          <property name="Parent" type="(so)" access="read"/>
          <method name="GetAttributes"><arg type="a{{ss}}" direction="out"/></method>
          <method name="GetChildren"><arg type="a(so)" direction="out"/></method>
          <method name="GetState"><arg type="au" direction="out"/></method>
          <method name="GetRoleName"><arg type="s" direction="out"/></method>
          <method name="GetInterfaces"><arg type="as" direction="out"/></method>
        </interface>
        <interface name="{document}">
          <method name="GetAttributeValue"><arg type="s"/><arg type="s" direction="out"/></method>
        </interface>
        <interface name="{collection}">
          <method name="GetMatches">
            <arg type="(aiia{{ss}}iaiiasib)"/><arg type="u"/><arg type="i"/><arg type="b"/>
            <arg type="a(so)" direction="out"/>
          </method>
        </interface>
        <interface name="{component}">
          <method name="GetExtents"><arg type="u"/><arg type="(iiii)" direction="out"/></method>
          <method name="GetAccessibleAtPoint">
            <arg type="i"/><arg type="i"/><arg type="u"/><arg type="(so)" direction="out"/>
          </method>
        </interface>
    </node>""")
    video_id = run_path(str(SCRIPT.with_name("firefox_site.py")))["SANDBOX_VIDEO_ID"]
    owner = conn.get_unique_name()
    prefix = "/org/a11y/atspi/accessible/"
    tree = {"root": ["1"], "1": ["2"], "2": ["3"], "3": ["4", "5"], "4": ["6"], "6": ["7"], "7": ["8"]}
    attributes = {"1": {"id": "main-window"}, "2": {"id": "tabbrowser-tabpanels"},
                  "3": {"class": "deck-selected"}, "4": {"tag": "browser"}, "5": {"tag": "browser"},
                  "8": {"tag": "video", "class": "video-stream html5-main-video"}}
    bounds = {"1": (20, 20, 800, 600), "4": (20, 100, 800, 520), "6": (20, 100, 800, 520),
              "7": (20, 100, 800, 510), "8": (100, 150, 640, 360)}
    changed_document_reads = 0

    def ref(key):
        return owner, prefix + key

    def prop(_bus, _sender, path, _iface, name):
        key = path.removeprefix(prefix)
        if name == "Name":
            assert key == "1"  # The accessibility sample never reads page text.
            return GLib.Variant("s", "Fixture — Mozilla Firefox")
        assert key in ("7", "8") and name == "Parent"
        return GLib.Variant("(so)", ref(str(int(key) - 1)))

    def called(_bus, _sender, path, _iface, method, args, invocation):
        nonlocal changed_document_reads
        key = path.removeprefix(prefix)
        mode = Path("geometry-mode").read_text()
        if method == "GetChildren":
            reply = GLib.Variant("(a(so))", ([ref(child) for child in tree.get(key, [])],))
        elif method == "GetAttributes":
            reply = GLib.Variant("(a{ss})", (attributes.get(key, {}),))
        elif method == "GetState":
            reply = GLib.Variant("(au)", ([0 if key == "5" else 1 << 25, 0],))
        elif method == "GetRoleName":
            assert key == "6"  # The hidden preloaded browser stays out of the probe.
            reply = GLib.Variant("(s)", ("document web",))
        elif method == "GetInterfaces":
            reply = GLib.Variant("(as)", ([accessible, component],))
        elif method == "GetAttributeValue":
            assert key == "6" and args.unpack() == ("DocURL",)
            changed_document_reads += mode == "changed-document"
            exact = mode != "other-video" and changed_document_reads < 2
            reply = GLib.Variant("(s)", ("https://www.youtube.com/watch?v=" + (video_id if exact else "other"),))
        elif method == "GetMatches":
            rule, _order, count, traverse = args.unpack()
            assert key == "6" and rule[2] == {"tag": "video"} and count == 2 and traverse
            if mode == "slow":
                time.sleep(.3)
            matches = [ref("8"), ref("9")] if mode == "two-videos" else [ref("8")]
            reply = GLib.Variant("(a(so))", (matches,))
        elif method == "GetExtents":
            assert args.unpack() == (1,)
            box = bounds[key]
            if key == "8" and mode == "scrolled":
                box = (100, 70, 640, 360)
            if key == "7" and mode == "clipped":
                box = (20, 100, 800, 300)
            reply = GLib.Variant("((iiii))", (box,))
        elif method == "GetAccessibleAtPoint":
            assert key == "6" and args.unpack()[2] == 1
            reply = GLib.Variant("((so))", (ref("6" if mode == "blocked" else "8"),))
        else:
            raise AssertionError(method)
        invocation.return_value(reply)

    for key in (*tree, "5", "8"):
        interfaces = [accessible]
        if key in bounds:
            interfaces.append(component)
        if key == "6":
            interfaces.extend((document, collection))
        for interface in interfaces:
            conn.register_object(prefix + key, xml.lookup_interface(interface), called, prop)
    Path("geometry-ready").touch()
    GLib.MainLoop().run()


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
        assert "NOOKEN_APP_THEME" not in os.environ
        assert os.environ.get("GTK_THEME") == "Adwaita:dark"
        assert os.environ["GTK_USE_PORTAL"] == "0"
        assert os.environ["NO_CHROME_XDG_PORTAL_FILE_DIALOG"] == "1"
        return
    assert os.environ["GTK_USE_PORTAL"] == "1"
    assert "NO_CHROME_XDG_PORTAL_FILE_DIALOG" not in os.environ

    conn = connect()
    if scenario == "foreign_player":
        return playback(conn, True)
    if scenario == "sandbox_player":
        return playback(conn, False, sandbox=True)
    if scenario == "sandbox_document":
        return firefox_accessibility(conn)
    if scenario == "playback":
        assert subprocess.call([*sys.orig_argv[:3], __file__, "--browser", "foreign_player", *sys.argv[3:]],
                               start_new_session=True) == 0
        return playback(conn, False)
    flags = Gio.DBusCallFlags.NO_AUTO_START

    def call(interface, method, params, path=ROOT, bus=conn):
        return bus.call_sync(NAME, path, interface, method, params, None, flags, 3000).unpack()

    version = call("org.freedesktop.DBus.Properties", "Get", GLib.Variant("(ss)", (CHOOSER, "version")))
    assert version == (4,)
    assert "NOOKEN_APP_THEME" not in os.environ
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

    if scenario == "plugin_link":
        call("org.freedesktop.portal.OpenURI", "OpenURI", GLib.Variant(
            "(ssa{sv})", ("", "nooken://install/harbor-lens", {"handle_token": GLib.Variant("s", "install")})))
        assert wait("install") == (0, {})
        return

    if scenario == "activation":
        started = conn.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus",
                                 "org.freedesktop.DBus", "StartServiceByName",
                                 GLib.Variant("(su)", (NOISY_SERVICE, 0)), None, flags, 3000)
        assert started.unpack() == (1,)
        choose("after_activation")
        assert wait("after_activation") == (1, {})
        return
    if scenario.startswith("cast_"):
        return screencast(scenario, conn, call, choose, wait, replies)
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
        endpoint = self.root / "nooken-aB123x/wayland"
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
            self.env["NOOKEN_APP_THEME"] = "dark"
        script = str(Path(__file__).resolve())
        helper = [*self.python, "-c", SOURCE]
        if no_gio:
            helper.insert(1, "-S")  # Only the supervisor loses site-packages.
        if collision:
            self.env.pop("G_DBUS_DEBUG")
            helper = ["/usr/bin/dbus-run-session", "--", *self.python, script, "--hold-name", *helper]
        else:
            helper.extend(["--private-bus", "--session"])
        helper.extend([*self.python, script, "--browser", scenario, "--profile=example path", "about:blank"])
        self.proc = subprocess.Popen(helper, env=self.env, cwd=self.root, stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
        self.addCleanup(self.close)
        if not collision and not no_gio and Path(self.env["WAYLAND_DISPLAY"]).is_socket():
            # The supervisor announces its private status tray bus before any application requests.
            handshake = self.read()
            self.assertEqual(set(handshake), {"tray_bus"})
            self.assertRegex(handshake["tray_bus"], r"^unix:(path|abstract)=.+")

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
        self.env["NOOKEN_APP_THEME"] = "dark"
        self.start("theme")
        for name in ("light", "system"):
            request = self.read()
            for value in ("bogus", name, name):
                self.proc.stdin.write((json.dumps({"theme": value}) + "\n").encode())
            self.write(request["id"], "cancelled")
        self.finished()

    def test_plugin_link_reaches_the_game(self):
        address = str(self.root / "open")
        self.env["NOOKEN_WEB_LINK_SOCKET"] = address
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as inbox:
            inbox.bind(address)
            inbox.settimeout(5)
            self.start("plugin_link")
            self.assertEqual(inbox.recv(256), b"nooken://install/harbor-lens")
        self.finished()

    def test_activated_service_output_stays_off_the_control_pipe(self):
        services = self.root / "dbus-1/services"
        services.mkdir(parents=True)
        self.env["XDG_DATA_HOME"] = str(self.root)
        command = shlex.join([*self.python, str(Path(__file__).resolve()), "--noisy-service"])
        (services / (NOISY_SERVICE + ".service")).write_text(
            f"[D-BUS Service]\nName={NOISY_SERVICE}\nExec={command}\n")
        self.start("activation")
        request = self.read()
        self.assertEqual(request["mode"], "open")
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

    def test_browser_site_classification_checks_the_committed_host(self):
        from runpy import run_path

        classify = run_path(str(SCRIPT.with_name("firefox_site.py")))["firefox_site_url"]
        self.assertIsNone(classify(""))
        for url in ("https://www.youtube.com/watch?v=x7f", "https://YOUTUBE.com:443/",
                    "https://m.youtube.com/"):
            self.assertEqual(classify(url), "youtube", url)
        for url in ("https://mail.google.com/mail/u/0/", "https://MAIL.GOOGLE.COM:443/"):
            self.assertEqual(classify(url), "gmail", url)
        for url in ("about:blank", "http://www.youtube.com", "https://www.youtube.com.example.net/",
                    "https://example.net/www.youtube.com", "https://www.youtube.com@example.net",
                    "https://example.net@www.youtube.com", "https://www.youtube.com:8443/",
                    "https://www.youtube.com:bad/", "https://www.you\\\\tube.com/", "blob:https://youtube.com/",
                    " https://youtube.com/", "https://www.you\\ntube.com/",
                    "https://accounts.google.com/?continue=https://mail.google.com/", "https://gmail.com/",
                    "http://mail.google.com/", "https://mail.google.com.example.net/",
                    "https://mail.google.com@example.net", "https://mail.google.com:8443/"):
            self.assertEqual(classify(url), "", url)

    def test_sandbox_band_cue_only_uses_the_exact_media(self):
        from runpy import run_path

        definitions = run_path(str(SCRIPT.with_name("firefox_site.py")))
        matches = definitions["sandbox_video_url"]
        sample = definitions["firefox_band_playback"]
        video_id = definitions["SANDBOX_VIDEO_ID"]
        source = "https://www.youtube.com/watch?v=" + video_id
        self.assertTrue(matches(source + "&t=6s"))
        self.assertFalse(matches(source + "&v=fictional"))
        self.assertFalse(matches(source.replace("www.youtube.com", "youtube.example")))
        self.assertFalse(matches(source.replace("/watch", "/results")))
        self.assertFalse(matches(source.replace("https:", "http:")))

        metadata = {"xesam:url": source, "mpris:length": 24_000_000, "xesam:title": "Private title"}
        properties = {"PlaybackStatus": "Playing", "Position": 6_000_000, "Metadata": metadata}
        self.assertEqual(sample(properties), {"state": "playing", "position": 6.0})
        properties["PlaybackStatus"] = "Paused"
        self.assertEqual(sample(properties), {"state": "paused", "position": 6.0})
        properties["Position"] = 24_000_000
        self.assertEqual(sample(properties), {"state": "stopped"})
        properties.update(PlaybackStatus="Playing", Position=15_000_000)
        self.assertEqual(sample(properties), {"state": "playing", "position": 15.0})

        metadata.update({"xesam:title": "Feel Good Inc.", "xesam:artist": ["Gorillaz"],
                         "xesam:url": "https://example.invalid/media"})
        self.assertIsNone(sample(properties))
        del metadata["xesam:url"]
        self.assertIsNone(sample(properties))
        self.assertEqual(sample(properties, confirmed=True), {"state": "playing", "position": 15.0})
        metadata["xesam:artist"] = ["Harbor ensemble"]
        self.assertIsNone(sample(properties, confirmed=True))

    def test_sandbox_band_follows_private_player_without_a_selected_document(self):
        # This mock owns the private Firefox MPRIS name but serves no AT-SPI
        # documents. Only the playback clock should reach either window.
        self.env.update(NOOKEN_BROWSER_CONTROL="firefox", NOOKEN_BROWSER_SITE="1")
        self.start("sandbox_player")
        owner = self.read()["player"]["owner"]

        def probe(title, identifier, state):
            request = {"browser_site": {"id": identifier, "title": title, "size": [800, 600]}}
            self.proc.stdin.write((json.dumps(request) + "\n").encode())
            self.assertEqual(self.read(), {"browser_site": identifier,
                                          "playback": {"state": state, "position": 6.5}})

        def control(action):
            self.proc.stdin.write((json.dumps({"player": owner, "action": action}) + "\n").encode())
            return self.read()["player"]

        probe("Calendar", "a" * 32, "playing")
        self.assertFalse(control("pause")["playing"])
        probe("Mail", "b" * 32, "paused")
        self.assertTrue(control("play")["playing"])
        probe("Calendar", "c" * 32, "playing")
        self.assertIsNone(control("raise"))
        self.finished()

    def test_browser_video_rect_only_reports_a_fully_visible_current_video(self):
        self.env.update(NOOKEN_BROWSER_CONTROL="firefox", NOOKEN_BROWSER_SITE="1")
        self.start("sandbox_document")
        self.wait_for_browser("geometry-ready")

        def probe(mode, size=(800, 600)):
            (self.root / "geometry-mode").write_text(mode)
            identifier = "c" * 32
            request = {"browser_site": {"id": identifier, "title": "Fixture — Mozilla Firefox", "size": size}}
            self.proc.stdin.write((json.dumps(request) + "\n").encode())
            return self.read()

        response = {"browser_site": "c" * 32, "site": "youtube", "playback": {"state": "stopped"}}
        self.assertEqual(probe("full"), dict(response, video_rect=[0.1, 130 / 600, 0.8, 0.6]))
        self.assertEqual(probe("full", size=(801, 600)), response)
        for mode in ("scrolled", "clipped", "blocked", "two-videos", "other-video", "slow"):
            self.assertEqual(probe(mode), response, mode)
        self.assertEqual(probe("changed-document"), {"browser_site": "c" * 32, "playback": {"state": "stopped"}})
        self.proc.stdin.close()
        self.finished()

    def test_busy_name(self):
        self.start("fallback", collision=True)
        self.finished()

    def test_other_session(self):
        self.start("identity")
        self.finished()

    def test_private_player_controls_and_metadata(self):
        self.start("playback")
        playing = self.read()["player"]
        owner = playing["owner"]
        self.assertEqual(playing, dict(owner=owner, playing=True, title="Cove radio", can_pause=True, can_raise=True))

        def send(action, player=owner):
            self.proc.stdin.write((json.dumps(dict(player=player, action=action)) + "\n").encode())

        send("raise", ":1.999")
        send("play")
        send("pause")
        self.assertEqual(self.read()["player"], dict(playing, playing=False, title=""))
        send("play")
        self.assertEqual(self.read()["player"], playing)
        send("raise")
        self.assertIsNone(self.read()["player"])
        self.finished()

    def test_screencast_unavailable(self):
        self.env["NOOKEN_SHARE_HELPER"] = str(self.root / "missing")
        self.start("cast_disabled")
        self.finished()

    @unittest.skipUnless(os.access("/usr/bin/pipewire", os.X_OK), "PipeWire unavailable")
    def test_screencast_consent(self):
        self.env["NOOKEN_SHARE_HELPER"] = "/usr/bin/false"
        self.start("cast_consent")
        for number in range(1, 6):
            self.assertEqual(self.read(), dict(id=number, mode="screencast", types=3 if number == 1 else 2))
            if number == 1:
                self.write(999, "ok")
                self.write(number, "cancelled")
            elif number >= 3:
                self.write(number, "ok", socket=str(self.root / "absent"),
                           source_type=1 if number == 3 else 2, width=0 if number == 5 else 640,
                           height=360, secret="oops" if number == 4 else "a" * 32)
            self.assertEqual(self.read(), dict(id=number, mode="screencast", cancelled=True))
        self.finished()

    def test_screencast_private_remote_and_handoff(self):
        self.run_screencast("cast_stream")

    def test_screencast_restores_after_unused_chrome_session(self):
        self.run_screencast("cast_probe")

    def test_screencast_restores_with_overlapping_chrome_sessions(self):
        self.run_screencast("cast_overlap")

    def test_screencast_revoke_during_handoff(self):
        self.run_screencast("cast_revoke")

    def test_screencast_preview_exit_without_close(self):
        self.run_screencast("cast_abandon")

    def wait_for_browser(self, name):
        deadline = time.monotonic() + 5
        while not (self.root / name).exists():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(.005)

    def run_screencast(self, scenario):
        if not os.access("/usr/bin/pipewire", os.X_OK) or not os.access(SHARE_HELPER, os.X_OK):
            self.skipTest("Requires PipeWire and a built nooken-share")
        kind = 1 if scenario == "cast_probe" else 2
        self.env["NOOKEN_SHARE_HELPER"] = str(SHARE_HELPER)
        addr = str(self.root / "frames")
        with socket.socket(socket.AF_UNIX) as server:
            server.bind(addr)
            server.listen()
            server.settimeout(5)
            self.start(scenario)
            for number in (1, 2):
                if scenario == "cast_revoke" and number == 2:
                    chooser = self.read()
                    self.assertEqual((chooser["mode"], chooser["id"]), ("open", 2))
                    self.write(1, "cancelled")
                    self.write(2, "cancelled")
                    break
                request = dict(id=number, mode="screencast", types=kind)
                if number == 2:
                    request["restore_id"] = 1
                self.assertEqual(self.read(), request)
                self.write(number, "ok", source_type=kind, width=640, height=360, socket=addr, secret="a" * 32)
                with server.accept()[0] as frames:
                    frames.settimeout(5)
                    self.assertEqual(frames.recv(32, socket.MSG_WAITALL), b"a" * 32)
                    closed = dict(id=number, mode="screencast", cancelled=True)
                    if number == 1:
                        if scenario != "cast_revoke":
                            # Force a clean producer exit before Session.Close.
                            # Let a full portal poll elapse in that gap.
                            self.wait_for_browser("preview")
                            frames.shutdown(socket.SHUT_WR)
                            self.assertEqual(frames.recv(1), b"")
                            self.assertFalse(select.select([self.proc.stdout], [], [], .21)[0])
                            if scenario == "cast_abandon":
                                self.assertEqual(self.read(), closed)
                                self.finished()
                                return
                            (self.root / "close_preview").touch()
                        closed["handoff"] = True
                    else:
                        self.wait_for_browser("streaming")
                        self.write(number, "cancelled")
                    self.assertEqual(self.read(), closed)
                    self.assertEqual(frames.recv(1), b"")
            self.assertEqual(self.read(), dict(id=3, mode="screencast", types=kind))
            self.write(3, "cancelled")
            self.assertEqual(self.read(), dict(id=3, mode="screencast", cancelled=True))
            self.finished()


if __name__ == "__main__":
    if sys.argv[1:2] == ["--browser"]:
        browser(sys.argv[2])
    elif sys.argv[1:2] == ["--hold-name"]:
        sys.exit(hold_name())
    elif sys.argv[1:2] == ["--noisy-service"]:
        noisy_service()
    else:
        unittest.main()
