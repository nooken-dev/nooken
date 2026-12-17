"""A StatusNotifier host on the desktop session bus, tied to Godot's socket."""

import base64
import functools
import json
import os
import re
import secrets
import sys

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf, Gio, GLib

DBUS = "org.freedesktop.DBus"
PROPERTIES = DBUS + ".Properties"
WATCHERS = ("org.kde.StatusNotifierWatcher", "org.freedesktop.StatusNotifierWatcher")
PATH = "/StatusNotifierWatcher"
ITEM = "org.kde.StatusNotifierItem"
MENU = "com.canonical.dbusmenu"
GONE = "This tray item has closed. Refresh the tray."
LIMIT = 48
SIZE = 40
V = GLib.Variant
T = GLib.VariantType.new
FLAGS = Gio.DBusCallFlags.NO_AUTO_START
XML = """<node><interface name="{}">
  <method name="RegisterStatusNotifierItem"><arg type="s"/></method>
  <method name="RegisterStatusNotifierHost"><arg type="s"/></method>
  <property name="RegisteredStatusNotifierItems" type="as" access="read"/>
  <property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
  <property name="ProtocolVersion" type="i" access="read"/>
  <signal name="StatusNotifierItemRegistered"><arg type="s"/></signal>
  <signal name="StatusNotifierItemUnregistered"><arg type="s"/></signal>
  <signal name="StatusNotifierHostRegistered"/>
</interface></node>"""


def field(props, name, signature="s", default=""):
    value = props.lookup_value(name, T(signature))
    return value.unpack() if value is not None and value.get_size() <= 4096 else default


def title(text):
    return " ".join(text.split())[:120]


def png(pixels):
    ok, raw = pixels.save_to_bufferv("png", [], [])
    return base64.b64encode(raw).decode("ascii") if ok and len(raw) < 12 * 1024 else ""


@functools.lru_cache(maxsize=1)
def theme():
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk
    icons = Gtk.IconTheme.new()
    icons.set_custom_theme("Adwaita")
    return icons, Gtk.IconLookupFlags.FORCE_SIZE


@functools.lru_cache(maxsize=128)
def named_icon(name):
    # An item is allowed to name a themed icon, never to ask us to read an
    # arbitrary path. Electron and Qt can also provide pixels directly.
    if not re.fullmatch(r"[\w.+ -]{1,200}", name):
        return ""
    try:
        icons, flags = theme()
        return png(icons.load_icon(name, SIZE, flags))
    except (ImportError, ValueError, GLib.Error):
        return ""


def pixmap(icons):
    if icons is None:
        return ""
    best = None
    for i in range(min(icons.n_children(), 32)):
        icon = icons.get_child_value(i)
        w, h = [icon.get_child_value(j).get_int32() for j in (0, 1)]
        data = icon.get_child_value(2)
        if 0 < w <= 512 and 0 < h <= 512 and data.get_size() == w * h * 4:
            score = abs(max(w, h) - SIZE)
            if not best or score < best[0]:
                best = score, w, h, data
    if not best:
        return ""
    _, w, h, data = best
    # SNI supplies network-order ARGB32. GdkPixbuf consumes RGBA.
    argb = data.get_data_as_bytes().get_data()
    rgba = bytearray(len(argb))
    for output, source in enumerate((1, 2, 3, 0)):
        rgba[output::4] = argb[source::4]
    pixels = GdkPixbuf.Pixbuf.new_from_bytes(
        GLib.Bytes.new(bytes(rgba)), GdkPixbuf.Colorspace.RGB, True, 8, w, h, w * 4)
    factor = SIZE / max(w, h)
    return png(pixels.scale_simple(max(1, round(w * factor)), max(1, round(h * factor)),
                                   GdkPixbuf.InterpType.BILINEAR))


class Item:
    def __init__(self, owner, path):
        self.owner, self.path = owner, path
        self.id = secrets.token_hex(16)
        self.interface = ITEM
        self.row = None
        self.menu = ""
        self.entries = {}

    def update(self, props):
        name = title(field(props, "Title")) or title(field(props, "Id"))
        status = field(props, "Status") or "Active"
        if not name or status not in ("Active", "NeedsAttention"):
            return
        path = field(props, "Menu", "o")
        if path in ("/", "/NO_DBUSMENU"):
            path = ""
        if self.menu != path:
            self.entries.clear()
            self.menu = path
        self.menu_only = field(props, "ItemIsMenu", "b", False)
        for prefix in (["AttentionIcon", "Icon"] if status == "NeedsAttention" else ["Icon"]):
            icon = named_icon(field(props, prefix + "Name")) or pixmap(
                props.lookup_value(prefix + "Pixmap", T("a(iiay)")))
            if icon:
                break
        self.row = dict(id=self.id, title=name, icon=icon, status=status, menu=bool(path))


class Tray:
    """One watcher and host for one session, with its own item namespace."""

    def __init__(self, address, closed):
        self.closed = closed
        self.bus = Gio.DBusConnection.new_for_address_sync(
            address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT |
            Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION)
        self.bus.set_exit_on_close(False)
        self.closed_handler = self.bus.connect("closed", self.disconnect)
        self.items = {}
        self.interfaces = []
        self.objects = []
        self.subscription = self.bus.signal_subscribe(
            DBUS, DBUS, "NameOwnerChanged", "/org/freedesktop/DBus",
            None, Gio.DBusSignalFlags.NONE, self.changed)
        # Never displace, or queue behind, another desktop watcher.
        for name in WATCHERS:
            if self.dbus("NameHasOwner", name, "(b)"):
                self.follow(name)
                return
        for name in WATCHERS:
            info = Gio.DBusNodeInfo.new_for_xml(XML.format(name))
            self.objects.append(self.bus.register_object(
                PATH, info.interfaces[0], self.register, self.property))
            if self.claim(name):
                self.interfaces.append(name)
            elif not self.interfaces:
                self.follow(name)
                return

    def disconnect(self, *_):
        # Release callbacks holding the per-app registry after its bus closes.
        self.bus.disconnect(self.closed_handler)
        self.bus.signal_unsubscribe(self.subscription)
        for obj in self.objects:
            self.bus.unregister_object(obj)
        self.items.clear()
        self.closed()

    def call(self, dest, path, iface, method, params, reply):
        return self.bus.call_sync(dest, path, iface, method, params, T(reply), FLAGS, 450, None)

    def dbus(self, method, name, reply="(s)"):
        params = V("(su)", (name, 4)) if method == "RequestName" else V("(s)", (name,))
        return self.call(DBUS, "/org/freedesktop/DBus", DBUS, method, params, reply).unpack()[0]

    def claim(self, name):
        return self.dbus("RequestName", name, "(u)") in (1, 4)  # Primary or already owner

    def follow(self, name):
        self.watcher = name
        self.external = self.dbus("GetNameOwner", name)
        host = name.removesuffix("Watcher") + "Host-" + str(os.getpid())
        if self.claim(host):
            self.call(self.external, PATH, name, "RegisterStatusNotifierHost", V("(s)", (host,)), "()")

    def refresh_external(self):
        if not self.external:
            self.follow(self.watcher)
        result = self.call(self.external, PATH, PROPERTIES, "Get",
                           V("(ss)", (self.watcher, "RegisteredStatusNotifierItems")), "(v)")
        names = result.get_child_value(0).get_variant()
        if names.get_type_string() != "as" or names.get_size() > 65536:
            raise ValueError
        current = names.unpack()[:LIMIT]
        for key in list(self.items):
            if key not in current:
                del self.items[key]
        for key in current:
            if key not in self.items:
                try:
                    self.add(key)
                except (GLib.Error, ValueError):
                    continue

    def property(self, _bus, _sender, _path, _iface, name):
        if name == "RegisteredStatusNotifierItems":
            return V("as", list(self.items))
        if name == "IsStatusNotifierHostRegistered":
            return V("b", True)  # This connection is itself a host.
        return V("i", 0)

    def announce(self, key, event):
        for iface in self.interfaces:
            self.bus.emit_signal(None, PATH, iface, "StatusNotifierItem" + event, V("(s)", (key,)))
            change = {"RegisteredStatusNotifierItems": V("as", list(self.items))}
            self.bus.emit_signal(None, PATH, PROPERTIES, "PropertiesChanged",
                                 V("(sa{sv}as)", (iface, change, [])))

    def changed(self, _bus, _sender, _path, _iface, _signal, params):
        name, old, _new = params.unpack()
        if not old:
            return
        if not self.interfaces and name == self.watcher and old == self.external:
            self.items.clear()
            self.external = None
        for key, item in list(self.items.items()):
            if item.owner == old and name in (item.owner, key.partition("/")[0]):
                del self.items[key]
                self.announce(key, "Unregistered")

    def add(self, service, sender=None):
        name, _, suffix = service.partition("/")
        name = name or sender
        path = "/" + suffix if "/" in service else "/StatusNotifierItem"
        if (not service or len(service) > 1024 or not name or not Gio.dbus_is_name(name)
                or not V.is_object_path(path)):
            raise ValueError
        owner = self.dbus("GetNameOwner", name)
        if owner == self.bus.get_unique_name() or not Gio.dbus_is_unique_name(owner):
            raise ValueError
        if sender and sender != owner:
            # Qt may use a second connection from the same process.
            if (self.dbus("GetConnectionUnixProcessID", sender, "(u)") !=
                    self.dbus("GetConnectionUnixProcessID", owner, "(u)")):
                raise ValueError
        if any(item.owner == owner and item.path == path for item in self.items.values()):
            return
        if len(self.items) >= LIMIT:
            raise ValueError
        key = name + path if sender else service
        self.items[key] = Item(owner, path)
        self.announce(key, "Registered")

    def register(self, _bus, sender, _path, iface, method, params, invocation):
        try:
            if iface not in self.interfaces or params.get_size() > 1028:
                raise ValueError
            service, = params.unpack()
            if method == "RegisterStatusNotifierItem":
                self.add(service, sender)
            elif Gio.dbus_is_name(service) and self.dbus("GetNameOwner", service) == sender:
                self.bus.emit_signal(None, PATH, iface, "StatusNotifierHostRegistered", None)
            else:
                raise ValueError
            invocation.return_value(None)
        except (GLib.Error, ValueError):
            invocation.return_dbus_error(DBUS + ".Error.InvalidArgs", "Invalid tray registration")

    def status(self, done):
        if not self.interfaces:
            self.refresh_external()
        # Query in parallel, only while the panel is open. Slow clients cannot
        # stall registration and the deadline is independent of the item count.
        self.pending = len(self.items)
        self.done = done
        for item in self.items.values():
            item.row = None
            self.fetch(item)
        if not self.pending:
            self.done()

    def fetch(self, item):
        self.bus.call(item.owner, item.path, PROPERTIES, "GetAll", V("(s)", (item.interface,)),
                      T("(a{sv})"), FLAGS, 400, None, self.received, item)

    def received(self, bus, result, item):
        try:
            props = bus.call_finish(result).get_child_value(0)
            fallback = props.n_children() == 0
            if props.get_size() <= 4 * 1024 * 1024:
                item.update(props)
        except GLib.Error as error:
            fallback = Gio.DBusError.get_remote_error(error) in (
                DBUS + ".Error.UnknownInterface", DBUS + ".Error.InvalidArgs")
        if item.interface == ITEM and fallback:
            item.interface = "org.freedesktop.StatusNotifierItem"
            self.fetch(item)
            return
        if not item.row:
            item.entries.clear()
        self.pending -= 1
        if not self.pending:
            self.done()

    def click(self, item, args):
        action = args["action"]
        if action == "menu":
            entry = item.entries.pop(args["entry"], None)
            # Menu IDs can be recycled. Before dispatch, check that the app
            # still offers the same visible, enabled command.
            current = entry and self.menu_entries(item, entry[0]).get(entry)
            if not current or not current["enabled"]:
                return dict(error="The menu changed. Open it again.")
            _, number, _, submenu = entry
            if submenu:
                return self.layout(item, number)
            self.call(item.owner, item.menu, MENU, "Event",
                      V("(isvu)", (number, "clicked", V("i", 0), 0)), "()")
            item.entries.clear()
            return dict(ok=True)
        if action == "activate" and item.menu_only:
            action = "context"
        if action == "context" and item.menu:
            return self.layout(item, 0)
        method = {"activate": "Activate", "secondary": "SecondaryActivate",
                  "context": "ContextMenu"}[action]
        try:
            self.call(item.owner, item.path, item.interface, method,
                      V("(ii)", (args.get("x") or 0, args.get("y") or 0)), "()")
        except GLib.Error as error:
            if (action == "activate" and item.menu and
                    Gio.DBusError.get_remote_error(error) == DBUS + ".Error.UnknownMethod"):
                return self.layout(item, 0)
            raise
        return dict(ok=True)

    def layout(self, item, parent):
        item.entries.clear()
        try:
            self.call(item.owner, item.menu, MENU, "AboutToShow", V("(i)", (parent,)), "(b)")
        except GLib.Error:
            pass  # Static menus may only implement GetLayout and Event.
        rows = []
        for entry, row in self.menu_entries(item, parent).items():
            key = secrets.token_hex(16)
            if row["enabled"]:
                item.entries[key] = entry
            rows.append(dict(id=key, **row))
        return dict(ok=True, menu=rows)

    def menu_entries(self, item, parent):
        keys = ["type", "label", "visible", "enabled", "children-display", "toggle-state"]
        layout = self.call(item.owner, item.menu, MENU, "GetLayout",
                           V("(iias)", (parent, 1, keys)), "(u(ia{sv}av))")
        if layout.get_size() > 256 * 1024:
            raise ValueError
        children = layout.get_child_value(1).get_child_value(2)
        rows = {}
        for i in range(min(children.n_children(), 96)):
            node = children.get_child_value(i).get_variant()
            if node.get_type_string() != "(ia{sv}av)":
                continue
            number = node.get_child_value(0).get_int32()
            props = node.get_child_value(1)
            label = title(re.sub("_(.?)", r"\1", field(props, "label")))
            if (not label or not field(props, "visible", "b", True)
                    or field(props, "type") == "separator"):
                continue
            submenu = field(props, "children-display") == "submenu"
            enabled = field(props, "enabled", "b", True)
            row = dict(title=label, enabled=enabled, submenu=submenu)
            state = field(props, "toggle-state", "i", -1)
            if state in (0, 1):
                row["checked"] = bool(state)
            rows[parent, number, label, submenu] = row
        return rows


class Host:
    def __init__(self):
        self.loop = GLib.MainLoop()
        self.desktop = Tray(os.environ["DBUS_SESSION_BUS_ADDRESS"], self.loop.quit)
        self.sessions = {"": self.desktop}
        self.output = sys.stdout
        if sys.argv[1:] == ["--apps"]:
            self.output = open(0, "w", closefd=False)
            GLib.io_add_watch(1, GLib.PRIORITY_DEFAULT, GLib.IO_IN, self.attach)

    def attach(self, *_):
        token, address = os.read(1, 2048).decode().split("\n", 1)
        if token not in self.sessions and len(self.sessions) <= LIMIT:
            try:
                self.sessions[token] = Tray(address, lambda: self.sessions.pop(token, None))
            except (GLib.Error, ValueError):
                pass  # The app may have closed ahead of the launch notification.
        return True

    def reply(self, result):
        print(json.dumps(result), file=self.output, flush=True)

    def finished(self):
        self.pending -= 1
        if self.pending:
            return
        rows = []
        for token, tray in self.sessions.items():
            for item in tray.items.values():
                if item.row and len(rows) < LIMIT:
                    rows.append(dict(item.row, token=token) if token else item.row)
        self.reply(dict(items=rows, watcher=bool(self.desktop.interfaces)))

    def click(self, args):
        for token, tray in self.sessions.items():
            for item in tray.items.values():
                if item.row and item.id == args["id"]:
                    result = tray.click(item, args)
                    if token and result.get("ok"):
                        result["token"] = token
                    return result
        return dict(error=GONE)

    def read(self, *_):
        line = sys.stdin.buffer.readline(1024)
        if not line:
            self.loop.quit()
            return False
        try:
            args = json.loads(line)
            if args["action"] == "status":
                self.pending = len(self.sessions)
                for tray in self.sessions.values():
                    try:
                        tray.status(self.finished)
                    except (GLib.Error, ValueError):
                        tray.items.clear()
                        self.finished()
            else:
                self.reply(self.click(args))
        except (GLib.Error, ValueError):
            self.reply(dict(error="The tray app did not respond. Refresh the tray."))
        return True

    def run(self):
        GLib.io_add_watch(0, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, self.read)
        self.loop.run()


if __name__ == "__main__":
    Host().run()
