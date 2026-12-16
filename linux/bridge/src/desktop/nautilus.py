"""One private GNOME Files portal request. Embedded by the Linux bridge."""

import json
import os
import signal
import subprocess
import sys
import time

CHOOSER = "org.freedesktop.impl.portal.FileChooser"
SERVICES = ("org.gnome.Nautilus", "org.gnome.Nautilus.Devel")
CANCELLED = {"status": "cancelled"}


def error(message):
    return {"status": "error", "error": message}


def text(value):
    if not isinstance(value, str) or "\0" in value:
        raise ValueError
    value.encode("utf-8")
    return value


def options(request):
    """Translate Godot pattern groups to GtkFileFilter variants."""
    if not isinstance(request, dict):
        raise ValueError
    mode = request.get("mode")
    if mode not in ("open", "multiple", "folder", "save"):
        raise ValueError
    folder = text(request.get("folder"))
    name = text(request.get("name", ""))
    filters = request.get("filters", [])
    if (not os.path.isabs(folder) or os.path.basename(name) != name
            or name in (".", "..") or not isinstance(filters, list)):
        raise ValueError

    # ^ay is a NUL-terminated bytestring in the Nautilus backend.
    result = {"current_folder": GLib.Variant("ay", folder.encode() + b"\0")}
    if mode == "save":
        if name:
            result["current_name"] = GLib.Variant("s", name)
    else:
        result["multiple"] = GLib.Variant("b", mode == "multiple")
        result["directory"] = GLib.Variant("b", mode == "folder")
    groups = {}
    for index, item in enumerate(filters):
        patterns, label, mime = (text(item).split(";", 2) + ["", ""])[:3]
        rules = [(kind, part.strip()) for kind, field in enumerate((patterns, mime))
                 for part in field.split(",") if part.strip()]
        if rules:
            groups[index] = (label.strip() or patterns.strip() or mime.strip(), rules)
    if mode == "folder":
        groups.clear()
    if groups:
        choices = list(groups.values())
        result["filters"] = GLib.Variant("a(sa(us))", choices)
        result["current_filter"] = GLib.Variant("(sa(us))", choices[0])
    return mode, text(request.get("title", "")), result, groups


def selection(mode, groups, response, result):
    if response == 1:
        return CANCELLED
    if response != 0:
        return error("Files could not complete this request.")
    uris = result.get("uris")
    invalid = error("Choose a local file or folder.")
    if not isinstance(uris, list) or not uris or (mode != "multiple" and len(uris) != 1):
        return invalid
    paths = []
    try:
        for uri in uris:
            # Do not silently reinterpret a remote hostname, query, or
            # fragment as a different local file. Escaped ? and # are valid.
            if "?" in text(uri) or "#" in uri:
                return invalid
            path, host = GLib.filename_from_uri(uri)
            if (host or "").lower() not in ("", "localhost") or not os.path.isabs(text(path)):
                return invalid
            paths.append(path)
    except (GLib.Error, ValueError):
        return invalid
    value = {"status": "ok", "paths": paths}
    # Keep the original index even when an empty filter was skipped.
    matches = [i for i, group in groups.items() if group == result.get("current_filter")]
    if len(matches) == 1:
        value["current_filter"] = matches[0]
    return value


def run_picker(binary, request):
    mode, title, opts, groups = options(request)
    address = os.environ.get("DBUS_SESSION_BUS_ADDRESS", "")
    if not address.startswith("unix:") or not os.path.isabs(os.environ.get("WAYLAND_DISPLAY", "")):
        return error("The picker needs a private Wayland session.")
    if not os.path.isabs(binary) or not os.access(binary, os.X_OK):
        return error("Install GNOME Files 47 or later to choose files.")

    # Connect only to dbus-run-session's explicit bus. Never discover or
    # activate an existing desktop portal through the host's environment.
    flags = Gio.DBusConnectionFlags
    bus = Gio.DBusConnection.new_for_address_sync(
        address, flags.AUTHENTICATION_CLIENT | flags.MESSAGE_BUS_CONNECTION, None, None)
    bus.set_exit_on_close(False)
    # The modal Files process queries libadwaita's standard appearance hint.
    Appearance(bus)
    os.environ.pop("PUFFIN_APP_THEME", None)
    sender = bus.get_unique_name()[1:].replace(".", "_")
    handle = f"{PORTAL}/request/{sender}/puffin"
    params = GLib.Variant("(osssa{sv})", (handle, "io.github.milewski.PuffinBay", "", title, opts))
    method = "SaveFile" if mode == "save" else "OpenFile"
    no_start = Gio.DBusCallFlags.NO_AUTO_START
    loop = GLib.MainLoop()
    reply = owner = None
    parent = os.getppid()
    deadline = time.monotonic() + 15
    unavailable = error("Could not open the GNOME Files picker. It requires Nautilus 47 or later.")

    def finish(value):
        nonlocal reply
        if reply is None:
            reply = value
            loop.quit()
        return False

    def cancel(*_):
        return finish(CANCELLED)

    def done(connection, pending):
        nonlocal owner
        # The backend has already unexported its per-request object, even
        # for a user Cancel. Only interrupted requests need an explicit Close.
        owner = None
        try:
            value = selection(mode, groups, *connection.call_finish(pending).unpack())
        except (GLib.Error, TypeError, ValueError):
            value = unavailable
        finish(value)

    def ready(connection, _name, unique):
        nonlocal owner
        if owner or reply:
            return
        try:
            # Do not send paths to another instance, even on a misconfigured bus.
            pid, = connection.call_sync(
                "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                "GetConnectionUnixProcessID", GLib.Variant("(s)", (unique,)),
                GLib.VariantType.new("(u)"), no_start, 1000, None).unpack()
            if os.getpgid(pid) != child.pid:
                finish(unavailable)
                return
            owner = unique
            # G_MAXINT disables Gio's normal 25-second interactive timeout.
            connection.call(owner, PORTAL, CHOOSER, method, params,
                            GLib.VariantType.new("(ua{sv})"), no_start, GLib.MAXINT, None, done)
        except (GLib.Error, OSError, ValueError):
            finish(unavailable)

    def check():
        if parent != os.getppid() or bus.is_closed():
            return cancel()
        if child.poll() is not None or (not owner and time.monotonic() > deadline):
            return finish(unavailable)
        return True

    for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        GLib.unix_signal_add(GLib.PRIORITY_HIGH, sig, cancel)
    # Input EOF delimits the request. If Rust drops the return pipe while
    # the dialog is open, there is no consumer left for its selection.
    GLib.io_add_watch(1, GLib.PRIORITY_HIGH, GLib.IO_ERR | GLib.IO_HUP | GLib.IO_NVAL, cancel)
    env = dict(os.environ, GDK_BACKEND="wayland", GTK_USE_PORTAL="0", GSK_RENDERER="cairo")
    for key in ("DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY", "DBUS_STARTER_ADDRESS",
                "DBUS_STARTER_BUS_TYPE", "DESKTOP_STARTUP_ID", "XDG_ACTIVATION_TOKEN"):
        env.pop(key, None)
    child = subprocess.Popen([binary, "--gapplication-service"], env=env, start_new_session=True,
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
    try:
        for name in SERVICES:
            Gio.bus_watch_name_on_connection(bus, name, Gio.BusNameWatcherFlags.NONE, ready, None)
        GLib.timeout_add(150, check)
        loop.run()
        return reply or unavailable
    finally:
        if owner and reply is CANCELLED and not bus.is_closed():
            try:
                bus.call_sync(owner, handle, "org.freedesktop.impl.portal.Request", "Close",
                              None, None, no_start, 300, None)
            except GLib.Error:
                pass  # Normal Cancel already removed this request object.
        # This service and any wrapper share a new process group. Never use
        # Nautilus --quit, which could reach a separately running instance.
        try:
            os.killpg(child.pid, signal.SIGTERM)
            try:
                child.wait(timeout=.75)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        child.wait()


def main():
    global GLib, Gio
    # Inherited GDBus tracing includes entire calls and writes to stdout.
    os.environ.pop("G_DBUS_DEBUG", None)
    try:
        from gi.repository import GLib, Gio
    except ImportError:
        return error("Install python3-gi to use the GNOME Files picker.")
    try:
        raw = sys.stdin.buffer.read()
        if not raw:
            return CANCELLED
        if len(sys.argv) != 2:
            raise ValueError
        return run_picker(sys.argv[1], json.loads(raw.decode("utf-8")))
    except (TypeError, ValueError, RecursionError):
        return error("Invalid file picker request.")
    except KeyboardInterrupt:
        return CANCELLED
    except Exception:
        # Exception messages can contain private filenames, titles or URIs.
        return error("Could not start GNOME Files on the private display.")


if __name__ == "__main__":
    try:
        sys.stdout.buffer.write(json.dumps(main(), ensure_ascii=False).encode("utf-8") + b"\n")
        sys.stdout.buffer.flush()
    except BrokenPipeError:
        os._exit(0)
