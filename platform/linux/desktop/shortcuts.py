"""GlobalShortcuts v1 backend for the outer Landside Sway session."""

import json
import signal
import subprocess
import threading
import time

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib


FRONTEND = "org.freedesktop.portal.Desktop"
BACKEND = "org.freedesktop.impl.portal.desktop.landside"
PATH = "/org/freedesktop/portal/desktop"
SHORTCUTS = "org.freedesktop.impl.portal.GlobalShortcuts"
SESSION = "org.freedesktop.impl.portal.Session"

# Only these dedicated chords can leave Sway. Never interpolate a D-Bus
# argument into a compositor command, bind individual letters or take Escape
# and F9 away from the game. Ctrl+Alt+D is the separate command-line slot.
KEYS = {
    "Ctrl+Alt+S": "Ctrl+Mod1+s",
    "Ctrl+Alt+Shift+S": "Ctrl+Mod1+Shift+s",
    "Ctrl+Alt+Escape": "Ctrl+Mod1+Escape",
    "Ctrl+Alt+Shift+V": "Ctrl+Mod1+Shift+v",
}


def choose_key(preferred):
    if not isinstance(preferred, str) or len(preferred) > 64:
        return None
    trigger = frozenset(preferred.lower().split("+"))
    for key in KEYS:
        if trigger == frozenset(key.lower().split("+")):
            return key
    if preferred.lower() in ("escape", "shift+escape"):
        return "Ctrl+Alt+Escape"
    if preferred.lower() in ("f9", "alt_r", "rightalt"):
        return "Ctrl+Alt+S"
    return None


def sway(command):
    try:
        result = subprocess.run(["swaymsg", "-q", "--", command], timeout=2)
        return result.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def binding(key, enable):
    for edge, flag in (("down", "--no-repeat"), ("up", "--release")):
        if enable:
            if not sway(f"bindsym {flag} {KEYS[key]} nop landside-{edge} {key}"):
                binding(key, False)
                return False
        else:
            sway(f"unbindsym {'--release' if edge == 'up' else ''} {KEYS[key]}")
    return True


class Session(dbus.service.Object):
    def __init__(self, portal, path):
        super().__init__(portal.bus, path)
        self.portal = portal
        self.path = path
        self.keys = {}

    def result(self):
        rows = [(ident, {"trigger_description": key}) for ident, key in self.keys.items()]
        return 0, {"shortcuts": dbus.Array(rows, signature="(sa{sv})")}

    @dbus.service.method(SESSION, in_signature="", out_signature="", sender_keyword="sender")
    def Close(self, sender=None):
        if self.portal.authorized(sender):
            self.release()

    def release(self):
        for key in self.keys.values():
            self.portal.owners.pop(key)
            binding(key, False)
        self.portal.sessions.pop(self.path)
        self.remove_from_connection()


class Portal(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, PATH)
        self.bus = bus
        self.sessions = {}
        self.owners = {}
        self.frontend = None
        bus.watch_name_owner(FRONTEND, self.owner_changed)

    def owner_changed(self, owner):
        if self.frontend != owner:
            for session in list(self.sessions.values()):
                session.release()
            self.frontend = owner

    def authorized(self, sender):
        return sender and sender == self.frontend

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.GetAll(interface)[name]

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return {"version": dbus.UInt32(1)} if interface == SHORTCUTS else {}

    @dbus.service.method(SHORTCUTS, in_signature="oosa{sv}", out_signature="ua{sv}", sender_keyword="sender")
    def CreateSession(self, handle, path, app_id, options, sender=None):
        if not self.authorized(sender) or path in self.sessions:
            return 2, {}
        self.sessions[path] = Session(self, path)
        return 0, {}

    @dbus.service.method(SHORTCUTS, in_signature="ooa(sa{sv})sa{sv}", out_signature="ua{sv}", sender_keyword="sender")
    def BindShortcuts(self, handle, path, shortcuts, parent, options, sender=None):
        session = self.sessions.get(path)
        if not self.authorized(sender) or session is None:
            return 2, {}
        for ident, details in shortcuts:
            if len(self.owners) == len(KEYS):
                break
            key = choose_key(details.get("preferred_trigger", ""))
            if key and key not in self.owners and ident not in session.keys and binding(key, True):
                self.owners[key] = (path, ident)
                session.keys[ident] = key
        return session.result()

    @dbus.service.method(SHORTCUTS, in_signature="oo", out_signature="ua{sv}", sender_keyword="sender")
    def ListShortcuts(self, handle, path, sender=None):
        if not self.authorized(sender) or path not in self.sessions:
            return 2, {}
        return self.sessions[path].result()

    @dbus.service.signal(SHORTCUTS, signature="osta{sv}")
    def Activated(self, path, ident, timestamp, options):
        pass

    @dbus.service.signal(SHORTCUTS, signature="osta{sv}")
    def Deactivated(self, path, ident, timestamp, options):
        pass

    def dispatch(self, command):
        parts = command.split()
        if len(parts) == 3 and parts[0] == "nop" and parts[2] in self.owners:
            callback = {"landside-down": self.Activated, "landside-up": self.Deactivated}.get(parts[1])
            if callback:
                callback(*self.owners[parts[2]], time.monotonic_ns() // 1_000_000, {})


def listen(portal, loop, events):
    try:
        for line in events:
            command = json.loads(line).get("binding", {}).get("command", "")
            if command.startswith("nop landside-"):
                GLib.idle_add(portal.dispatch, command)
    finally:
        GLib.idle_add(loop.quit)


def main():
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    portal = Portal(bus)
    loop = GLib.MainLoop()
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, loop.quit)
    with subprocess.Popen(["swaymsg", "-m", "-r", "-t", "subscribe", '["binding"]'],
                          stdout=subprocess.PIPE) as watch:
        threading.Thread(target=listen, args=(portal, loop, watch.stdout), daemon=True).start()
        name = dbus.service.BusName(BACKEND, bus=bus, do_not_queue=True)
        try:
            loop.run()
        finally:
            for session in list(portal.sessions.values()):
                session.release()
            watch.terminate()


if __name__ == "__main__":
    main()
