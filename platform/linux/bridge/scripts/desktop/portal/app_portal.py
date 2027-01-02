"""Private file, screen sharing, appearance and playback for one nested app."""

import fcntl
import json
import os
import re
import secrets
import select
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
from collections import deque
from pathlib import Path

CHOOSER = "org.freedesktop.portal.FileChooser"
OPEN_URI = "org.freedesktop.portal.OpenURI"
REQUEST = "org.freedesktop.portal.Request"
OUT_LIMIT = 64 * 1024
IN_LIMIT = 1024 * 1024

# The public frontend returns a handle immediately. Only the matching private
# caller receives the subsequent Response. All unrelated portals fail locally.
XML = f"""<node>
  <interface name="{CHOOSER}">
    <property name="version" type="u" access="read"/>
    <method name="OpenFile">
      <arg type="s"/><arg type="s"/><arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
    <method name="SaveFile">
      <arg type="s"/><arg type="s"/><arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
  </interface>
  <interface name="{OPEN_URI}">
    <property name="version" type="u" access="read"/>
    <method name="OpenURI">
      <arg type="s"/><arg type="s"/><arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
    <method name="OpenFile">
      <arg type="s"/><arg type="h"/><arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
    <method name="OpenDirectory">
      <arg type="s"/><arg type="h"/><arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
  </interface>
  <interface name="{REQUEST}">
    <method name="Close"/>
    <signal name="Response"><arg type="u"/><arg type="a{{sv}}"/></signal>
  </interface>
</node>"""


def local_path(value):
    if not value:
        return ""
    if not isinstance(value, list) or len(value) > 4097:
        raise ValueError
    raw = bytes(value).removesuffix(b"\0")
    if b"\0" in raw or not raw.startswith(b"/"):
        return ""
    return raw.decode("utf-8")


def godot_filters(opts):
    groups = opts.get("filters", [])
    current = opts.get("current_filter")
    if not isinstance(groups, list) or len(groups) > 256:
        raise ValueError
    if current:
        groups = [current] + [entry for entry in groups if entry != current]
    result, originals = [], []
    for label, rules in groups:
        if not isinstance(label, str) or not isinstance(rules, list):
            raise ValueError
        fields = ([], [])
        for kind, rule in rules:
            # Godot uses semicolons between fields and commas within fields.
            if (type(kind) is int and kind in (0, 1) and isinstance(rule, str)
                    and rule.strip() and not re.search("[,;]", rule)):
                fields[kind].append(rule)
        if any(fields):
            entry = ", ".join(fields[0]) + " ; " + label.replace(";", " ")
            if fields[1]:
                entry += " ; " + ", ".join(fields[1])
            result.append(entry)
            # Only return complete original browser filters, never reconstructed ones.
            complete = sum(map(len, fields)) == len(rules)
            originals.append((label, rules) if complete else None)
    return result, originals


def request_line(number, method, title, opts):
    mode = ("save" if method == "SaveFile" else "folder" if opts.get("directory") is True
            else "multiple" if opts.get("multiple") is True else "open")
    current = local_path(opts.get("current_file"))
    folder = os.path.dirname(current) or local_path(opts.get("current_folder")) or os.path.expanduser("~")
    name = os.path.basename(current) or opts.get("current_name", "")
    if not os.path.isabs(folder) or not isinstance(name, str):
        raise ValueError
    if name in (".", "..") or os.path.basename(name) != name:
        name = ""
    filters, originals = ([], []) if mode == "folder" else godot_filters(opts)
    record = dict(id=number, mode=mode, title=title, folder=folder, name=name, filters=filters)
    line = (json.dumps(record, ensure_ascii=False, separators=(",", ":")) + "\n").encode()
    if len(line) > OUT_LIMIT:
        raise ValueError
    return mode, line, originals


def selected_uris(mode, paths):
    if not isinstance(paths, list) or not paths or (mode != "multiple" and len(paths) != 1):
        raise ValueError
    uris = []
    for path in paths:
        if not isinstance(path, str) or "\0" in path or not os.path.isabs(path):
            raise ValueError
        path.encode("utf-8")
        uris.append(GLib.filename_to_uri(path, None))
    return uris


class Playback:
    """Watch only players started in this portal's private app session."""

    PATH = "/org/mpris/MediaPlayer2"
    ROOT = "org.mpris.MediaPlayer2"
    PLAYER = ROOT + ".Player"
    PROPS = "org.freedesktop.DBus.Properties"

    def __init__(self, portal, controls):
        self.portal = portal
        self.controls = controls
        self.players = {}
        self.current = None
        self.chrome = False
        self.tab_job = None
        # Subscribe before spawning the app. There is no pre-existing player
        # to enumerate on this newly created bus.
        portal.bus.signal_subscribe(
            "org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged",
            "/org/freedesktop/DBus", self.ROOT, Gio.DBusSignalFlags.MATCH_ARG0_NAMESPACE,
            self.owner_changed)
        if self.controls:
            portal.bus.signal_subscribe(None, self.PROPS, "PropertiesChanged", self.PATH, None,
                                        Gio.DBusSignalFlags.NONE, self.changed)

    def owner_changed(self, _bus, _sender, _path, _iface, _signal, args):
        name, previous, owner = args.unpack()
        if not name.startswith(self.ROOT + "."):
            return
        if self.players.pop(previous, None) is not None:
            self.publish()
        try:
            if not owner:
                return
            pid = self.portal.dbus("GetConnectionUnixProcessID", "(s)", (owner,))
            if os.getsid(pid) != self.portal.app_pid:
                return
        except (GLib.Error, OSError):
            return
        firefox = (self.portal.browser_site and pid == self.portal.app_pid
                   and (name == self.ROOT + ".firefox" or name.startswith(self.ROOT + ".firefox.")))
        if not self.controls and not firefox:
            return
        self.players[owner] = {"chrome": self.chrome and pid == self.portal.app_pid, "sandbox_firefox": firefox}
        if self.controls:
            for interface in (self.ROOT, self.PLAYER):
                self.fetch(owner, interface)

    def fetch(self, owner, interface):
        self.portal.bus.call(
            owner, self.PATH, self.PROPS, "GetAll", GLib.Variant("(s)", (interface,)),
            GLib.VariantType.new("(a{sv})"), Gio.DBusCallFlags.NO_AUTO_START, 1000, None,
            self.fetched, owner)

    def fetched(self, bus, result, owner):
        try:
            props = bus.call_finish(result).get_child_value(0)
        except GLib.Error:
            return
        self.update(owner, props)

    def changed(self, _bus, owner, _path, _iface, _signal, args):
        if owner not in self.players or args.get_type_string() != "(sa{sv}as)":
            return
        interface = args.get_child_value(0).get_string()
        if interface not in (self.ROOT, self.PLAYER):
            return
        self.update(owner, args.get_child_value(1))
        if args.get_child_value(2).n_children():
            self.fetch(owner, interface)

    def update(self, owner, props):
        state = self.players.get(owner)
        if state is None:
            return
        for key in ("CanControl", "CanPause", "CanPlay", "CanRaise", "PlaybackStatus"):
            value = props.lookup_value(key, GLib.VariantType.new("s" if key == "PlaybackStatus" else "b"))
            if value is not None:
                state[key] = value.unpack()
        metadata = props.lookup_value("Metadata", GLib.VariantType.new("a{sv}"))
        if metadata is not None:
            # No art, URLs, file paths, or other metadata cross the game pipe.
            value = metadata.lookup_value("xesam:title", GLib.VariantType.new("s"))
            title = value.get_string() if value is not None and value.get_size() < 4096 else ""
            title = " ".join(title.split())
            state["title"] = "" if "://" in title or title.startswith(("/", "~/")) else title[:96]
        if state.get("PlaybackStatus") == "Playing":
            state["active"] = True
        elif state.get("PlaybackStatus") != "Paused":
            state["active"] = False
        self.publish()

    def publish(self):
        current = None
        for owner, state in self.players.items():
            if not state.get("active"):
                continue
            playing = state["PlaybackStatus"] == "Playing"
            control = state.get("CanControl", False) and state.get("CanPause" if playing else "CanPlay", False)
            if playing or control:
                current = dict(owner=owner, playing=playing, can_pause=control,
                               can_raise=state.get("CanRaise", False) or (playing and state["chrome"]),
                               title=state.get("title", ""))
            if playing:
                break
        if current != self.current:
            self.current = current
            self.portal.send((json.dumps({"player": current}) + "\n").encode())

    def sample_band(self, video_selected, completed):
        owners = [owner for owner, state in self.players.items() if state["sandbox_firefox"]]
        if len(owners) != 1:
            completed(None)
            return
        owner = owners[0]
        # One private Firefox player carries playback across tabs and windows.
        self.portal.bus.call(
            owner, self.PATH, self.PROPS, "GetAll", GLib.Variant("(s)", (self.PLAYER,)),
            GLib.VariantType.new("(a{sv})"), Gio.DBusCallFlags.NO_AUTO_START, 250, None,
            self.band_sampled, (owner, video_selected, completed))

    def band_sampled(self, bus, result, request):
        owner, video_selected, completed = request
        try:
            props = bus.call_finish(result).get_child_value(0)
        except GLib.Error:
            completed(None)
            return
        player = self.players.get(owner)
        if not player or not player["sandbox_firefox"] or props.get_size() > OUT_LIMIT:
            completed(None)
            return
        confirmed = video_selected or player.get("band_confirmed", False)
        sample = firefox_band_playback(props.unpack(), confirmed)
        player["band_confirmed"] = bool(sample and sample["state"] != "stopped")
        completed(sample)

    def control(self, owner, action):
        current = self.current
        if not current or owner != current["owner"]:
            return
        if action == "raise" and current["can_raise"]:
            # Chrome exposes only the media controls over MPRIS. On an
            # explicit jump, ask this Chrome's tab strip for the playing tab.
            if not self.players[owner].get("CanRaise"):
                if self.tab_job is None or not self.tab_job.is_alive():
                    self.tab_job = threading.Thread(target=focus_chrome_tab, daemon=True,
                                                    args=(self.portal.bus, self.portal.app_pid))
                    self.tab_job.start()
                return
            interface, method = self.ROOT, "Raise"
        elif current["can_pause"] and action == ("pause" if current["playing"] else "play"):
            interface, method = self.PLAYER, action.capitalize()
        else:
            return
        # The unique owner cannot be rebound to a different player.
        self.portal.bus.call(owner, self.PATH, interface, method, None, None,
                             Gio.DBusCallFlags.NO_AUTO_START, 1000, None, None)


def link_command():
    return ["/usr/bin/python3", "-I", "-B",
            os.path.join(os.environ["NOOKEN_APP_LAUNCH_DIR"], "nooken-open.py")]


class Opener:
    """Pass a link to the app's open copy by starting its program once more."""

    def __init__(self, argv, installed):
        self.argv = argv
        self.installed = installed
        self.commands = []
        self.pending = deque()

    def open_link(self, _pid, link):
        if self.installed:
            # The entry that handles links can have different options.
            self.start([*link_command(), "--deliver", link])
        else:
            self.start([*self.argv, link])

    def start(self, args):
        self.pending.append(args)
        self.check()

    def check(self):
        self.commands = [command for command in self.commands if command.poll() is None]
        if not self.pending:
            return
        env = os.environ.copy()
        env.pop("MOZ_NEW_INSTANCE", None)
        env.pop("MOZ_NO_REMOTE", None)
        while self.pending and len(self.commands) < 10:
            args = self.pending.popleft()
            try:
                self.commands.append(subprocess.Popen(args, stdin=subprocess.DEVNULL,
                                                      stdout=subprocess.DEVNULL,
                                                      stderr=subprocess.DEVNULL, env=env,
                                                      start_new_session=True))
            except OSError:
                continue

    def close(self):
        # An app without an open copy to hand the link to is a window of ours.
        for command in self.commands:
            if command.poll() is None:
                command.terminate()


class Browser(Opener):
    def __init__(self, kind, argv):
        super().__init__(argv, False)
        self.kind = kind
        self.options = [arg for arg in argv[1:] if arg.startswith(
            ("--user-data-dir=", "--ozone-platform="))]

    def open_link(self, pid, link):
        self._open(pid, [link], False)

    def open(self, pid, urls, new_window):
        if not isinstance(urls, list) or len(urls) > 4:
            return
        if any(not isinstance(url, str) or not url.lower().startswith(("http://", "https://"))
               for url in urls):
            return
        self._open(pid, urls, new_window)

    def open_file(self, pid, path, kind):
        if self.kind == kind and isinstance(path, str) and os.path.isabs(path) and os.path.isfile(path):
            self._open(pid, [Gio.File.new_for_path(path).get_uri()], False)

    def _open(self, pid, urls, new_window):
        # The launcher has exec'd the installed browser. Keep its private
        # display and bus, but let the browser route this invocation normally.
        binary = os.readlink(f"/proc/{pid}/exe")
        if self.kind == "firefox" and os.path.basename(binary) in ("firefox", "firefox-bin"):
            profile = os.environ.get("NOOKEN_FIREFOX_PROFILE")
            if not profile:
                data = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
                profile = os.path.join(data, "nooken/firefox/default")
            args = [binary, "-profile", profile]
            if len(urls) > 1:
                # Firefox opens a list of -url arguments together. Individual
                # -new-tab commands can land in the preceding window.
                for url in urls:
                    args.extend(("-url", url))
            elif new_window:
                args.extend(("-new-window", urls[0] if urls else "about:blank"))
            elif urls:
                args.extend(("-new-tab", urls[0]))
        elif self.kind == "chrome" and os.path.basename(binary) == "chrome":
            args = [binary, *self.options]
            if new_window:
                args.append("--new-window")
            args.extend(urls)
        else:
            return
        self.start(args)


class Portal:
    def __init__(self, address, loop, enabled, opener, terminal, browser_site):
        self.loop = loop
        self.request = None
        self.sequence = 0
        self.incoming = bytearray()
        self.discard = False
        self.outgoing = bytearray()
        self.writer = None
        self.opener = opener
        self.browser = opener if isinstance(opener, Browser) else None
        self.terminal = terminal
        self.browser_site = browser_site
        self.site_running = False
        self.site_requests = deque()
        self.appearance = self.playback = self.cast = None
        flags = Gio.DBusConnectionFlags
        self.bus = Gio.DBusConnection.new_for_address_sync(
            address, flags.AUTHENTICATION_CLIENT | flags.MESSAGE_BUS_CONNECTION, None, None)
        self.bus.set_exit_on_close(False)
        if enabled or browser_site:
            self.playback = Playback(self, enabled)
        if not enabled:
            return
        self.interfaces = Gio.DBusNodeInfo.new_for_xml(XML)
        self.bus.register_object(PORTAL, self.interfaces.lookup_interface(CHOOSER),
                                 self.called, self.get_property)
        if os.environ.get("NOOKEN_WEB_LINK_SOCKET"):
            self.bus.register_object(PORTAL, self.interfaces.lookup_interface(OPEN_URI),
                                     self.open_uri, self.get_property)
        self.appearance = Appearance(self.bus)
        self.cast = None
        helper = os.environ.pop("NOOKEN_SHARE_HELPER", "")
        if (os.path.isabs(helper) and os.path.isfile(helper) and os.access(helper, os.X_OK)
                and os.access("/usr/bin/pipewire", os.X_OK)):
            self.cast = ScreenCast(self, helper)

    def dbus(self, method, signature, args):
        return self.bus.call_sync(
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
            method, GLib.Variant(signature, args), GLib.VariantType.new("(u)"),
            Gio.DBusCallFlags.NO_AUTO_START, 1000, None).unpack()[0]

    @staticmethod
    def get_property(*_):
        return GLib.Variant("u", 4)

    def owns(self, sender):
        # The shell in a hosted terminal can have its own process session.
        # Check its ancestry as well as the original application's session.
        pid = self.dbus("GetConnectionUnixProcessID", "(s)", (sender,))
        if os.getsid(pid) in (self.app_pid, *(command.pid for command in self.opener.commands)):
            return True
        if not self.terminal:
            return False
        for _ in range(64):
            if pid <= 1:
                return False
            with open(f"/proc/{pid}/stat", "rb") as status:
                pid = int(status.read().rsplit(b") ", 1)[1].split()[1])
            if pid == self.app_pid:
                return True
        return False

    @staticmethod
    def object_path(sender, opts, session=False):
        key = "session_handle_token" if session else "handle_token"
        token = opts[key] if key in opts else secrets.token_hex(16)
        if not isinstance(token, str) or not re.fullmatch("[a-zA-Z0-9_]{1,256}", token):
            raise ValueError
        kind = "session" if session else "request"
        return f"{PORTAL}/{kind}/{sender[1:].replace('.', '_')}/{token}"

    def called(self, _bus, sender, _path, interface, method, parameters, invocation):
        try:
            if not self.owns(sender):
                invocation.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "Wrong session")
                return
            if parameters.get_size() > 4 * OUT_LIMIT:
                raise ValueError
            _, title, opts = parameters.unpack()
            path = self.object_path(sender, opts)
            if self.request or self.outgoing or (self.cast and self.cast.request):
                if ((self.request and path == self.request["path"])
                        or (self.cast and path == self.cast.request)):
                    raise ValueError
                invocation.return_value(GLib.Variant("(o)", (path,)))
                self.respond(sender, path, 1)
                return
            self.sequence += 1
            mode, line, filters = request_line(self.sequence, method, title, opts)
            obj = self.bus.register_object(path, self.interfaces.lookup_interface(REQUEST), self.close)
            watch = Gio.bus_watch_name_on_connection(
                self.bus, sender, Gio.BusNameWatcherFlags.NONE, None, self.vanished)
            self.request = dict(id=self.sequence, mode=mode, sender=sender, path=path,
                                obj=obj, watch=watch, filters=filters)
        except (GLib.Error, OSError, TypeError, ValueError, OverflowError, RecursionError):
            invocation.return_dbus_error("org.freedesktop.portal.Error.InvalidArgument",
                                         "Cannot open the file chooser")
            return
        invocation.return_value(GLib.Variant("(o)", (path,)))
        self.send(line)

    def open_uri(self, _bus, sender, _path, _interface, method, parameters, invocation):
        try:
            if not self.owns(sender) or parameters.get_size() > 2 * OUT_LIMIT:
                raise ValueError
            _, target, opts = parameters.unpack()
            path = self.object_path(sender, opts)
            if method != "OpenURI":
                descriptors = invocation.get_message().get_unix_fd_list()
                if descriptors is None or not 0 <= target < descriptors.get_length():
                    raise ValueError
                fd = descriptors.get(target)
                try:
                    target = os.readlink(f"/proc/self/fd/{fd}")
                    if not target.startswith("/") or not os.path.samestat(os.fstat(fd), os.stat(target)):
                        raise ValueError
                    if method == "OpenDirectory" and not os.path.isdir(target):
                        target = os.path.dirname(target)
                finally:
                    os.close(fd)
            elif target.lower().startswith("file:"):
                target = Gio.File.new_for_uri(target).get_path()
                if target is None:
                    raise ValueError
            elif not re.match("[A-Za-z][A-Za-z0-9+.-]*:", target):
                raise ValueError
            if target.startswith("/") or target.lower().startswith(("http://", "https://", "nooken://install/")):
                data = target.encode("utf-8")
                if len(data) > 8192:
                    raise ValueError
                with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as channel:
                    channel.setblocking(False)
                    channel.sendto(data, os.environ["NOOKEN_WEB_LINK_SOCKET"])
            else:
                self.opener.start([*link_command(), "--open", target])
        except (GLib.Error, OSError, UnicodeError, TypeError, ValueError):
            invocation.return_dbus_error("org.freedesktop.portal.Error.InvalidArgument",
                                         "Cannot open this item in Nooken")
            return
        invocation.return_value(GLib.Variant("(o)", (path,)))
        self.respond(sender, path, 0)

    def respond(self, sender, path, code, uris=None, current_filter=None):
        values = {"uris": GLib.Variant("as", uris)} if uris else {}
        if uris and current_filter is not None:
            values["current_filter"] = GLib.Variant("(sa(us))", current_filter)
        try:
            self.bus.emit_signal(sender, path, REQUEST, "Response",
                                 GLib.Variant("(ua{sv})", (code, values)))
        except GLib.Error:
            self.loop.quit()

    def close(self, _bus, sender, path, _iface, _method, _args, invocation):
        if not self.request or (sender, path) != (self.request["sender"], self.request["path"]):
            invocation.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "Wrong request")
            return
        invocation.return_value(None)
        self.finish()

    def vanished(self, _bus, sender):
        if self.request and sender == self.request["sender"]:
            self.finish()

    def finish(self, code=None, uris=None, current_filter=None):
        request, self.request = self.request, None
        if not request:
            return
        Gio.bus_unwatch_name(request["watch"])
        self.bus.unregister_object(request["obj"])
        if code is None:
            # Request.Close does not produce a Response signal.
            self.send(b'{"id":%d,"cancelled":true}\n' % request["id"])
        else:
            self.respond(request["sender"], request["path"], code, uris, current_filter)

    def request_browser_site(self, request):
        if not isinstance(request, dict) or set(request) != {"id", "title", "size"}:
            return
        identifier, title, size = request["id"], request["title"], request["size"]
        if (not isinstance(identifier, str) or not re.fullmatch("[a-f0-9]{32}", identifier)
                or not isinstance(title, str) or not 0 < len(title) <= 4096
                or not isinstance(size, list) or len(size) != 2
                or any(type(dimension) is not int or not 1 <= dimension <= 8192 for dimension in size)
                or size[0] * size[1] > 8192 * 4320):
            return
        if len(self.site_requests) >= 8:
            self.send((json.dumps({"browser_site": identifier}) + "\n").encode())
            return
        self.site_requests.append((identifier, title, size))
        self.poll_browser_site()

    def poll_browser_site(self):
        if self.site_running or not self.site_requests:
            return
        identifier, title, size = self.site_requests.popleft()
        self.site_running = True

        def inspect():
            document = firefox_window_document(self.bus, self.app_pid, title, size)
            GLib.idle_add(self.browser_document, identifier, document)

        threading.Thread(target=inspect, daemon=True).start()

    def browser_document(self, identifier, document):
        site, video, rect = document or (None, False, None)
        if self.playback:
            self.playback.sample_band(video, lambda sample: self.finish_browser_site(
                identifier, site, rect, sample or {"state": "stopped"}))
        else:
            self.finish_browser_site(identifier, site, rect)
        return False

    def finish_browser_site(self, identifier, site, rect, playback=None):
        self.site_running = False
        response = {"browser_site": identifier}
        if site is not None:
            response["site"] = site
        if rect is not None:
            response["video_rect"] = rect
        if playback is not None:
            response["playback"] = playback
        self.send((json.dumps(response) + "\n").encode())
        self.poll_browser_site()
        return False

    def reply(self, raw):
        try:
            result = json.loads(raw.decode("utf-8"))
            if self.browser_site and isinstance(result, dict) and set(result) == {"browser_site"}:
                self.request_browser_site(result["browser_site"])
                return
            if self.browser and isinstance(result, dict) and set(result) == {"browse", "new_window"}:
                self.browser.open(self.app_pid, result["browse"], result["new_window"] is True)
                return
            if self.browser and isinstance(result, dict) and set(result) in ({"chrome_file"}, {"firefox_file"}):
                key, path = next(iter(result.items()))
                self.browser.open_file(self.app_pid, path, key.removesuffix("_file"))
                return
            if isinstance(result, dict) and set(result) == {"app_link"}:
                self.opener.open_link(self.app_pid, result["app_link"])
                return
            if self.appearance and isinstance(result, dict) and set(result) == {"theme"}:
                self.appearance.set_theme(result["theme"])
                return
            if self.playback and isinstance(result, dict) and set(result) == {"player", "action"}:
                self.playback.control(result["player"], result["action"])
                return
            if self.cast and isinstance(result, dict) and self.cast.reply(result):
                return
            if not self.request:
                return
            if not isinstance(result, dict) or type(result.get("id")) is not int:
                raise ValueError
            if result["id"] != self.request["id"]:
                return  # A reply can race a closed or replaced dialog.
            if result.get("status") == "ok":
                index = result.get("current_filter")
                filters = self.request["filters"]
                chosen = filters[index] if type(index) is int and 0 <= index < len(filters) else None
                self.finish(0, selected_uris(self.request["mode"], result.get("paths")), chosen)
            else:
                self.finish(1 if result.get("status") == "cancelled" else 2)
        except (GLib.Error, OSError, TypeError, ValueError, RecursionError):
            self.finish(2)

    def read(self, *_):
        try:
            chunk = os.read(0, 65536)
        except BlockingIOError:
            return True
        except OSError:
            chunk = b""
        if not chunk:
            self.loop.quit()
            return False
        for part in chunk.splitlines(keepends=True):
            if not self.discard:
                self.incoming.extend(part)
                if len(self.incoming) > IN_LIMIT:
                    self.discard = True
                    self.incoming.clear()
                    self.finish(2)
            if part.endswith(b"\n"):
                if not self.discard:
                    self.reply(self.incoming)
                self.discard = False
                self.incoming.clear()
        return True

    def send(self, line):
        # Do not block D-Bus or accumulate unbounded data if the game stops
        # reading while a client repeatedly opens and closes requests.
        if len(self.outgoing) + len(line) > 2 * OUT_LIMIT:
            self.loop.quit()
            return
        self.outgoing.extend(line)
        if self.writer is None and self.write():
            self.writer = GLib.io_add_watch(1, GLib.PRIORITY_DEFAULT, GLib.IO_OUT, self.write)

    def write(self, *_):
        try:
            count = os.write(1, self.outgoing)
            del self.outgoing[:count]
        except BlockingIOError:
            return True
        except OSError:
            self.loop.quit()
            return False
        if self.outgoing:
            return True
        self.writer = None
        return False


def gtk3_dark_alias():
    # Minimal installations ship Adwaita inside libgtk-3, but omit its
    # Adwaita-dark name. GTK_THEME would prevent live theme changes. Keep
    # the resource alias private and remove it with this app's session.
    dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    style = "themes/Adwaita-dark/gtk-3.0/gtk.css"
    if any(os.path.isfile(os.path.join(path, style)) for path in dirs.split(":")):
        return None
    try:
        root = tempfile.TemporaryDirectory(prefix="nooken-gtk-")
        path = os.path.join(root.name, style)
        os.makedirs(os.path.dirname(path))
        with open(path, "w", encoding="utf-8") as css:
            css.write('@import url("resource:///org/gtk/libgtk/theme/Adwaita/gtk-dark.css");\n')
        os.environ["XDG_DATA_DIRS"] = root.name + ":" + dirs
        return root
    except OSError:
        return None  # Keep the app usable on a full or read-only filesystem.


def launch(argv):
    display = os.environ.get("WAYLAND_DISPLAY", "")
    if (not os.path.isabs(argv[0]) or not os.path.isabs(display)
            or not re.search(r"/nooken-[A-Za-z0-9]{6}/wayland\Z", display)):
        return 1
    metadata = os.lstat(display)
    if not stat.S_ISSOCK(metadata.st_mode) or metadata.st_uid != os.getuid():
        return 1
    installed = os.environ.pop("NOOKEN_APP_INSTALLED", "") == "1"
    terminal = os.environ.pop("NOOKEN_APP_TERMINAL", "") == "1"
    document = os.environ.pop("NOOKEN_APP_DOCUMENT", "") == "1"
    if os.environ.pop("NOOKEN_APP_XWAYLAND", "") != "1":
        os.environ.pop("DISPLAY", None)
        os.environ.pop("XAUTHORITY", None)
        os.environ["GDK_BACKEND"] = "wayland"
    for key in ("WAYLAND_SOCKET", "DESKTOP_STARTUP_ID", "XDG_ACTIVATION_TOKEN",
                "G_DBUS_DEBUG", "DBUS_STARTER_ADDRESS", "DBUS_STARTER_BUS_TYPE"):
        os.environ.pop(key, None)
    address = os.environ.get("DBUS_SESSION_BUS_ADDRESS", "")
    if not address.startswith("unix:"):
        os.environ["DBUS_SESSION_BUS_ADDRESS"] = "disabled:"
    portal = loop = None
    control = os.environ.pop("NOOKEN_BROWSER_CONTROL", "")
    browser_site = (os.environ.pop("NOOKEN_BROWSER_SITE", "") == "1"
                    and not installed and control == "firefox")
    opener = Browser(control, argv) if control in ("chrome", "firefox") else Opener(argv, installed)
    enabled = os.environ.pop("NOOKEN_APP_PORTAL", "1") == "1"
    global Gio, GLib
    try:
        from gi.repository import Gio, GLib
        loop = GLib.MainLoop()
        if address.startswith("unix:"):
            portal = Portal(address, loop, enabled, opener, terminal, browser_site)
    except Exception:
        pass  # An unavailable portal must not prevent the app opening.
    if portal is None:
        loop = None
    # Claim the Secret Service before the app can ask for it.
    keyring = None
    host_keyring = host_keyring_address(os.environ)
    if portal is not None:
        try:
            keyring = SecretService(address, host_keyring)
        except Exception:
            pass  # Apps fall back to their own storage.

    theme = os.environ.pop("NOOKEN_APP_THEME", "system")
    use_portal = bool(portal and enabled)
    os.environ["GTK_USE_PORTAL"] = "1" if use_portal else "0"
    os.environ["GIO_USE_PORTALS"] = "1" if use_portal and os.environ.get("NOOKEN_WEB_LINK_SOCKET") else "0"
    if use_portal:
        os.environ.pop("NO_CHROME_XDG_PORTAL_FILE_DIALOG", None)
    else:
        os.environ["NO_CHROME_XDG_PORTAL_FILE_DIALOG"] = "1"
        if theme in ("dark", "light"):
            os.environ["GTK_THEME"] = "Adwaita:" + theme
    parent = os.getppid()

    def stop(*_):
        if loop:
            loop.quit()
            return False
        raise SystemExit(0)

    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        if loop:
            GLib.unix_signal_add(GLib.PRIORITY_HIGH, sig, stop)
        else:
            signal.signal(sig, stop)
    alias = gtk3_dark_alias() if use_portal else None
    if use_portal and not installed and argv[0] == "/usr/bin/google-chrome-stable":
        portal.playback.chrome = True
        os.environ["ACCESSIBILITY_ENABLED"] = "1"
        os.environ["AT_SPI_BUS_ADDRESS"] = address
    if portal and browser_site:
        os.environ["GNOME_ACCESSIBILITY"] = "1"
        os.environ["AT_SPI_BUS_ADDRESS"] = address
    child = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)

    def running():
        # Even a normal Terminal can exit before a child window. The game
        # closes the supervisor's pipe when the last window releases this display.
        status = child.poll()
        return status is None or (status == 0 and (installed or terminal or document))

    try:
        if portal:
            portal.app_pid = child.pid
            os.set_blocking(0, False)
            os.set_blocking(1, False)
            if use_portal:
                portal.send((json.dumps({"tray_bus": address}) + "\n").encode())
            lost = GLib.IO_ERR | GLib.IO_HUP | GLib.IO_NVAL
            GLib.io_add_watch(0, GLib.PRIORITY_DEFAULT, GLib.IO_IN | lost, portal.read)
            GLib.io_add_watch(1, GLib.PRIORITY_HIGH, lost, stop)

            def check():
                if not running() or parent != os.getppid() or portal.bus.is_closed():
                    return stop()
                if portal.cast:
                    portal.cast.check()
                opener.check()
                return True

            GLib.timeout_add(200, check)
            loop.run()
            portal.finish()
        else:
            poller = select.poll()
            poller.register(0, select.POLLIN)
            while parent == os.getppid() and running():
                if poller.poll(200) and not os.read(0, 65536):
                    break
        return child.returncode or 0
    finally:
        opener.close()
        if portal and portal.cast:
            portal.cast.stop()
        if child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
                try:
                    child.wait(timeout=1.5)
                except subprocess.TimeoutExpired:
                    os.killpg(child.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            child.wait()
        if alias:
            alias.cleanup()
        if keyring:
            keyring.close()


def launch_with_firefox_profile(argv):
    mode = os.environ.pop("NOOKEN_SANDBOX_FIREFOX", "")
    if mode not in ("1", "restore"):
        return launch(argv)

    profile = Path(os.environ["NOOKEN_FIREFOX_PROFILE"])
    root = profile.parent
    # The supervisor outlives the game briefly after a crash. Hold the lock
    # until Firefox exits so the next launch can safely write the restart pref.
    fd = os.open(root / "launch.lock", os.O_CREAT | os.O_RDWR, 0o600)
    disconnected = select.poll()
    disconnected.register(0, select.POLLHUP | select.POLLERR)
    with os.fdopen(fd, "wb") as lock:
        deadline = time.monotonic() + 4
        while True:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise
                if disconnected.poll(50):
                    return 0

        if disconnected.poll(0):
            return 0

        prefs = profile / "prefs.js"
        if prefs.is_file() and (mode == "restore" or (root / "open").is_file()):
            with prefs.open("a", encoding="utf-8") as file:
                file.write('\nuser_pref("browser.sessionstore.resume_session_once", true);\n')

        return launch(argv)


def launch_with_bus(config, argv):
    # Activated services can write to the bus daemon's stdout. Keep that
    # stream away from the supervisor's JSON connection to the game.
    address_reader, address_writer = socket.socketpair()
    with address_reader, address_writer:
        address_reader.settimeout(3)
        fd = address_writer.fileno()
        with subprocess.Popen(
            ["/usr/bin/dbus-daemon", config, "--nofork", "--nopidfile", f"--print-address={fd}"],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            pass_fds=(fd,),
        ) as bus:
            address_writer.close()
            try:
                with address_reader.makefile("rb") as stream:
                    address = stream.readline(4096)
                address_reader.close()
                if not address.startswith(b"unix:") or not address.endswith(b"\n"):
                    return 1
                os.environ["DBUS_SESSION_BUS_ADDRESS"] = os.fsdecode(address[:-1])
                return launch_with_firefox_profile(argv)
            finally:
                bus.terminate()
                try:
                    bus.wait(timeout=1.5)
                except subprocess.TimeoutExpired:
                    bus.kill()


if __name__ == "__main__":
    try:
        if sys.argv[1] == "--private-bus":
            sys.exit(launch_with_bus(sys.argv[2], sys.argv[3:]))
        sys.exit(launch(sys.argv[1:]))
    except Exception:
        # Avoid forwarding command lines, titles, private paths or URLs.
        sys.exit(1)
