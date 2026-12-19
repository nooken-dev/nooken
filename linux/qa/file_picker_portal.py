#!/usr/bin/python3
"""A FileChooser portal activated on the chooser's private bus during QA."""

from contextlib import redirect_stderr
import json
import os
from pathlib import Path
import sys

import gi

os.environ["GTK_USE_PORTAL"] = "0"
gi.require_version("Gtk", "3.0")
from gi.repository import Gio, GLib, Gtk

DESKTOP = "org.freedesktop.portal.Desktop"
PORTAL = "/org/freedesktop/portal/desktop"
REQUEST = "org.freedesktop.portal.Request"
XML = """<node>
<interface name="org.freedesktop.portal.FileChooser">
  <method name="OpenFile">
    <arg type="s"/><arg type="s"/><arg type="a{sv}"/><arg type="o" direction="out"/>
  </method>
  <method name="SaveFile">
    <arg type="s"/><arg type="s"/><arg type="a{sv}"/><arg type="o" direction="out"/>
  </method>
</interface>
<interface name="org.freedesktop.portal.Request"><method name="Close"/></interface>
</node>"""


def main(root):
    root = Path(root)
    request = root / "file-picker-request.json"
    response = root / "file-picker-response.json"
    closed = root / "file-picker-closed"
    info = Gio.DBusNodeInfo.new_for_xml(XML)
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    loop = GLib.MainLoop()
    pending = {}

    def finish(handle):
        _, registration, window = pending.pop(handle)
        bus.unregister_object(registration)
        window.destroy()
        request.unlink()

    def close(_bus, _sender, handle, _iface, _method, _params, invocation):
        closed.write_text(handle)
        finish(handle)
        invocation.return_value(None)

    def choose(connection, sender, _path, _iface, method, params, invocation):
        parent, title, options = params.unpack()
        token = options["handle_token"]
        assert options["modal"] and not pending
        handle = f"{PORTAL}/request/{sender[1:].replace('.', '_')}/{token}"
        registration = connection.register_object(handle, info.interfaces[1], close)
        window = Gtk.Window(title=title)
        window.set_default_size(680, 450)
        window.add(Gtk.Label(label=title))
        window.show_all()
        pending[handle] = (sender, registration, window)
        invocation.return_value(GLib.Variant("(o)", (handle,)))
        options["current_folder"] = bytes(options["current_folder"]).rstrip(b"\0").decode()
        record = dict(handle=handle, method=method, parent=parent, title=title, options=options)
        tmp = request.with_suffix(".tmp")
        tmp.write_text(json.dumps(record))
        tmp.rename(request)

    def poll():
        if not response.exists():
            return True
        try:
            chosen = json.loads(response.read_text())
        except (OSError, ValueError):
            return True  # The game may still be writing the response.
        response.unlink()
        handle = chosen["handle"]
        if handle in pending:
            sender, _, _ = pending[handle]
            result = {}
            if chosen["status"] == 0:
                uris = [GLib.filename_to_uri(p, None) for p in chosen["paths"]]
                result["uris"] = GLib.Variant("as", chosen.get("uris", uris))
            bus.emit_signal(sender, handle, REQUEST, "Response",
                            GLib.Variant("(ua{sv})", (chosen["status"], result)))
            finish(handle)
        return True

    bus.set_exit_on_close(False)
    bus.connect("closed", lambda *_: loop.quit())
    bus.register_object(PORTAL, info.interfaces[0], choose)
    Gio.bus_own_name_on_connection(bus, DESKTOP, Gio.BusNameOwnerFlags.NONE, None, None)
    GLib.timeout_add(25, poll)
    loop.run()


if __name__ == "__main__":
    # Real desktop services sometimes log to stdout on activation.
    print("File chooser fixture started", flush=True)
    with (Path(sys.argv[1]) / "file-picker-portal.log").open("a", buffering=1) as log:
        with redirect_stderr(log):
            main(sys.argv[1])
