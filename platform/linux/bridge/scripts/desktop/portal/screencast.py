"""Private, consent-scoped ScreenCast portal. Embedded before app_portal.py."""

from dataclasses import dataclass
import socket
import time
import uuid

SCREENCAST = "org.freedesktop.portal.ScreenCast"
SESSION = "org.freedesktop.portal.Session"
CAST_XML = f"""<node>
  <interface name="{SCREENCAST}">
    <property name="version" type="u" access="read"/>
    <property name="AvailableSourceTypes" type="u" access="read"/>
    <property name="AvailableCursorModes" type="u" access="read"/>
    <method name="CreateSession">
      <arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
    <method name="SelectSources">
      <arg type="o"/><arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
    <method name="Start">
      <arg type="o"/><arg type="s"/><arg type="a{{sv}}"/><arg type="o" direction="out"/>
    </method>
    <method name="OpenPipeWireRemote">
      <arg type="o"/><arg type="a{{sv}}"/><arg type="h" direction="out"/>
    </method>
  </interface>
  <interface name="{SESSION}">
    <property name="version" type="u" access="read"/>
    <method name="Close"/>
    <signal name="Closed"><arg type="a{{sv}}"/></signal>
  </interface>
</node>"""

# A separate core per grant means the client's FD can only see the granted
# video source. No device discovery, session manager, host audio or host bus.
PIPEWIRE_CONFIG = """context.properties = { core.daemon = true core.name = pipewire-0 }
context.spa-libs = { support.* = support/libspa-support }
context.modules = [
    { name = libpipewire-module-protocol-native }
    { name = libpipewire-module-metadata }
    { name = libpipewire-module-spa-node-factory }
    { name = libpipewire-module-client-node }
    { name = libpipewire-module-access }
    { name = libpipewire-module-adapter }
    { name = libpipewire-module-link-factory }
]
context.objects = [
    { factory = spa-node-factory args = {
        factory.name = support.node.driver node.name = Dummy-Driver
        node.group = pipewire.dummy priority.driver = 20000
    } }
]
"""


@dataclass
class PendingCast:
    owner: str
    registration: int
    watch: int
    expires: float
    types: int = 0
    restore_token: str | None = None
    offer: bool = False


class ScreenCast:
    def __init__(self, portal, helper):
        self.portal = portal
        self.bus = portal.bus
        self.helper = helper
        self.xml = Gio.DBusNodeInfo.new_for_xml(CAST_XML)
        self.bus.register_object(PORTAL, self.xml.lookup_interface(SCREENCAST),
                                 self.called, self.property)
        self.session = self.request = self.number = None
        self.runtime = self.core = self.stream = self.client = None
        self.watch = self.session_registration = None
        self.handoff = self.token = self.restore_id = None
        self.pending = {}

    @staticmethod
    def property(_bus, _sender, _path, iface, name):
        if iface == SESSION:
            return GLib.Variant("u", 1)
        return GLib.Variant("u", {"version": 4, "AvailableSourceTypes": 3,
                                  "AvailableCursorModes": 1}[name])

    def signal(self, owner, path, interface, name, signature, args):
        try:
            self.bus.emit_signal(owner, path, interface, name, GLib.Variant(signature, args))
        except GLib.Error:
            self.portal.loop.quit()

    def respond(self, owner, path, code, **values):
        self.signal(owner, path, REQUEST, "Response", "(ua{sv})", (code, values))

    def called(self, _bus, sender, _path, _iface, method, parameters, invocation):
        session = None
        try:
            if not self.portal.owns(sender):
                raise PermissionError
            if parameters.get_size() > OUT_LIMIT:
                raise ValueError
            *args, opts = parameters.unpack()
            if method == "OpenPipeWireRemote":
                session = args[0]
                if session != self.session or sender != self.owner or self.phase != "ready":
                    raise PermissionError
                fds = Gio.UnixFDList.new()
                index = fds.append(self.client.fileno())
                self.client.close()
                self.client = None
                invocation.return_value_with_unix_fd_list(GLib.Variant("(h)", (index,)), fds)
                self.phase = "streaming"
                return
            path = self.portal.object_path(sender, opts)
            if method == "CreateSession":
                candidate = self.portal.object_path(sender, opts, session=True)
                # Chromium can prepare more than one session before it calls
                # Start. Only the started session may ask for or read pixels.
                if candidate == self.session or candidate in self.pending or len(self.pending) >= 8:
                    invocation.return_dbus_error("org.freedesktop.portal.Error.Failed",
                                                 "Cannot create another share session")
                    return
                registration = self.bus.register_object(
                    candidate, self.xml.lookup_interface(SESSION), self.close, self.property)
                watch = Gio.bus_watch_name_on_connection(
                    self.bus, sender, Gio.BusNameWatcherFlags.NONE, None, self.vanished)
                self.pending[candidate] = PendingCast(sender, registration, watch, time.monotonic() + 60)
                invocation.return_value(GLib.Variant("(o)", (path,)))
                # The portal ABI encodes session_handle as s, despite being an object path.
                self.respond(sender, path, 0, session_handle=GLib.Variant("s", candidate))
                return
            session = args[0]
            pending = self.pending.get(session)
            if not pending or sender != pending.owner:
                raise PermissionError
            if method == "SelectSources" and not pending.types:
                types = opts.get("types", 1)
                if type(types) is not int or not types & 3 or opts.get("cursor_mode", 1) != 1:
                    raise ValueError
                pending.restore_token = opts.get("restore_token")
                pending.offer = opts.get("persist_mode") == 1
                pending.types = types & 3
                invocation.return_value(GLib.Variant("(o)", (path,)))
                self.respond(sender, path, 0)
            elif method == "Start" and pending.types:
                if self.session or self.portal.request or self.portal.outgoing:
                    invocation.return_value(GLib.Variant("(o)", (path,)))
                    self.respond(sender, path, 1)
                    self.close_pending(session)
                    return
                self.registration = self.bus.register_object(
                    path, self.portal.interfaces.lookup_interface(REQUEST), self.close)
                self.pending.pop(session)
                self.session, self.owner = session, sender
                self.session_registration, self.watch = pending.registration, pending.watch
                self.types, self.offer = pending.types, pending.offer
                self.portal.sequence += 1
                self.number, self.request, self.phase = self.portal.sequence, path, "choosing"
                self.deadline = time.monotonic() + 1800
                invocation.return_value(GLib.Variant("(o)", (path,)))
                # Chromium closes its preview, then starts a fresh capture
                # session when the user clicks Share. Only that exact caller's
                # single-use token may request the same still-live source.
                grant, self.handoff = self.handoff, None
                if (grant and pending.offer and grant["owner"] == sender
                        and grant["token"] == pending.restore_token and grant["kind"] & pending.types
                        and time.monotonic() < grant["expires"]):
                    self.restore_id = grant["id"]
                    self.send(types=self.types, restore_id=self.restore_id)
                else:
                    self.send(types=self.types)
            else:
                raise ValueError
        except PermissionError:
            invocation.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "Wrong session")
        except (GLib.Error, OSError, ValueError, TypeError, OverflowError, RecursionError):
            invocation.return_dbus_error("org.freedesktop.portal.Error.InvalidArgument",
                                         "Invalid screen sharing request")
            if session and session == self.session and sender == self.owner:
                self.stop(2)
            elif (pending := self.pending.get(session)) and sender == pending.owner:
                self.close_pending(session)

    def send(self, **data):
        record = dict(id=self.number, mode="screencast", **data)
        self.portal.send((json.dumps(record) + "\n").encode())

    def reply(self, result):
        number = result.get("id")
        if type(number) is not int:
            return False
        if self.handoff and number == self.handoff["id"]:
            if result.get("status") != "ok":
                self.handoff = None
            return True
        if self.restore_id == number:
            if result.get("status") != "ok":
                self.stop(1)
            return True
        if self.number != number:
            return False
        if result.get("status") != "ok":
            self.stop(1 if result.get("status") == "cancelled" else 2)
            return True
        if self.phase != "choosing":
            return True
        try:
            kind, w, h = result["source_type"], result["width"], result["height"]
            source, secret = result["socket"], result["secret"]
            if (type(kind) is not int or kind not in (1, 2) or not kind & self.types
                    or not all(type(n) is int and 0 < n <= 8192 for n in (w, h))
                    or not isinstance(source, str) or not os.path.isabs(source)
                    or not re.fullmatch("[a-fA-F0-9]{32}", secret)):
                raise ValueError
            self.selection = (kind, w, h)
            self.input = (source, secret)
            self.runtime = tempfile.TemporaryDirectory(dir="/tmp", prefix="puffin-cast-")
            root = self.runtime.name
            self.remote = os.path.join(root, "pipewire-0")
            self.env = dict(HOME=root, XDG_CONFIG_HOME=root, XDG_RUNTIME_DIR=root,
                            PIPEWIRE_RUNTIME_DIR=root, PIPEWIRE_REMOTE="pipewire-0")
            config = os.path.join(root, "private.conf")
            with open(config, "x", encoding="ascii") as out:
                out.write(PIPEWIRE_CONFIG)
            self.core = subprocess.Popen(["/usr/bin/pipewire", "-c", config], env=self.env,
                                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
            self.phase = "starting"
            self.deadline = time.monotonic() + 8
            # Retire socket names promptly, without increasing idle polling.
            GLib.timeout_add(5, self.startup_poll, self.number)
        except (OSError, TypeError, ValueError, KeyError):
            self.stop(2)
        return True

    def startup_poll(self, number):
        if self.number != number or self.phase != "starting":
            return False
        self.check()
        return self.number == number and self.phase == "starting"

    def expire_preview(self, number):
        if self.number == number and self.phase == "closing":
            self.stop(2)
        return False

    def check(self):
        now = time.monotonic()
        if self.handoff and now >= self.handoff["expires"]:
            self.handoff = None
        for path, pending in tuple(self.pending.items()):
            if now >= pending.expires:
                self.close_pending(path)
        if not self.session:
            return
        try:
            if ((self.phase != "streaming" and now >= self.deadline)
                    or (self.core and self.core.poll() is not None)):
                self.stop(2)
                return
            if self.phase == "closing":
                return
            if self.stream and self.stream.poll() is not None:
                # Chromium can release the PipeWire preview just before it
                # sends Session.Close. Only that explicit Close may hand off.
                if self.phase == "streaming" and self.token and self.stream.returncode == 0:
                    self.phase = "closing"
                    self.deadline = now + .25
                    GLib.timeout_add(250, self.expire_preview, self.number)
                else:
                    self.stop(2)
                return
            if self.phase != "starting":
                return
            kind, w, h = self.selection
            if not self.stream:
                # Connect the caller's FD first, so we know the core is
                # already listening before launching the producer.
                self.client = socket.socket(socket.AF_UNIX)
                try:
                    self.client.connect(self.remote)
                except (FileNotFoundError, ConnectionRefusedError):
                    self.client.close()
                    self.client = None
                    return
                source, secret = self.input
                self.input = None
                with socket.socket(socket.AF_UNIX) as frames:
                    frames.connect(source)
                    frames.sendall(secret.encode("ascii"))
                    self.stream = subprocess.Popen([self.helper, str(w), str(h)], env=self.env,
                                                   stdin=frames, stdout=subprocess.PIPE)
                os.set_blocking(self.stream.stdout.fileno(), False)
            line = self.stream.stdout.readline(32)
            if not line:
                return
            node = int(line)
            if not 0 < node < 0xffffffff:
                raise ValueError
            # The producer connected. No further client needs a socket name.
            os.unlink(self.remote)
            if os.path.exists(self.remote + "-manager"):
                os.unlink(self.remote + "-manager")
            props = {"source_type": GLib.Variant("u", kind), "size": GLib.Variant("(ii)", (w, h))}
            streams = GLib.Variant("a(ua{sv})", [(node, props)])
            self.phase = "ready"
            self.deadline = time.monotonic() + 30
            self.bus.unregister_object(self.registration)
            values = {"streams": streams}
            if self.offer and self.restore_id is None:
                self.token = str(uuid.uuid4())
                values["restore_token"] = GLib.Variant("s", self.token)
                values["persist_mode"] = GLib.Variant("u", 1)
            self.respond(self.owner, self.request, 0, **values)
            self.request = None
        except (GLib.Error, OSError, TypeError, ValueError, OverflowError):
            self.stop(2)

    def close(self, _bus, sender, path, _iface, _method, _args, invocation):
        if (pending := self.pending.get(path)) and sender == pending.owner:
            invocation.return_value(None)
            self.close_pending(path)
            return
        if not self.session or sender != self.owner or path not in (self.request, self.session):
            invocation.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "Wrong session")
            return
        invocation.return_value(None)
        can_resume = self.phase == "streaming" or (
            self.phase == "closing" and time.monotonic() < self.deadline)
        self.stop(handoff=path == self.session and can_resume)

    def close_pending(self, path):
        pending = self.pending.pop(path)
        Gio.bus_unwatch_name(pending.watch)
        self.bus.unregister_object(pending.registration)
        self.signal(pending.owner, path, SESSION, "Closed", "(a{sv})", ({},))

    def vanished(self, _bus, sender):
        if self.session and sender == self.owner:
            self.stop()
        for path, pending in tuple(self.pending.items()):
            if sender == pending.owner:
                self.close_pending(path)
        if self.handoff and sender == self.handoff["owner"]:
            self.handoff = None

    def stop(self, code=None, handoff=False):
        if not self.session:
            return
        self.handoff = None
        if handoff and self.token:
            self.handoff = dict(id=self.number, owner=self.owner, kind=self.selection[0],
                                token=self.token, expires=time.monotonic() + 2)
        self.token = self.restore_id = None
        if self.request:
            self.bus.unregister_object(self.registration)
            if code is not None:
                self.respond(self.owner, self.request, code)
        if self.number:
            if self.handoff:
                self.send(cancelled=True, handoff=True)
            else:
                self.send(cancelled=True)
        if self.watch:
            Gio.bus_unwatch_name(self.watch)
        self.bus.unregister_object(self.session_registration)
        self.signal(self.owner, self.session, SESSION, "Closed", "(a{sv})", ({},))
        self.session = self.request = self.number = None
        self.input = None
        if self.client:
            self.client.close()
            self.client = None
        for process in (self.stream, self.core):
            if process:
                process.terminate()
                try:
                    process.wait(timeout=.4)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                if process.stdout:
                    process.stdout.close()
        self.stream = self.core = None
        if self.runtime:
            self.runtime.cleanup()
            self.runtime = None
