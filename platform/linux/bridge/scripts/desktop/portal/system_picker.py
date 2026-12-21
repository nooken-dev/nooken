"""Request the Linux chooser on Puffin Bay’s private Wayland display."""

from contextlib import contextmanager
import json
import os
import secrets
import select
import signal
import subprocess
import sys

DESKTOP = "org.freedesktop.portal.Desktop"
PORTAL = "/org/freedesktop/portal/desktop"
CHOOSER = "org.freedesktop.portal.FileChooser"
REQUEST = "org.freedesktop.portal.Request"
CANCELLED = {"status": "cancelled"}


class PortalUnavailable(Exception):
    pass


def error(message):
    return {"status": "error", "error": message}


def text(value):
    if not isinstance(value, str) or "\0" in value:
        raise ValueError
    value.encode("utf-8")
    return value


def filter_groups(request):
    """Keep each Godot filter group and its original index."""
    if request["mode"] == "folder":
        return {}
    filters = request["filters"]
    groups = {}
    for index, item in enumerate(filters):
        patterns, label, mime = (text(item).split(";", 2) + ["", ""])[:3]
        rules = [(kind, part.strip()) for kind, field in enumerate((patterns, mime))
                 for part in field.split(",") if part.strip()]
        if rules:
            groups[index] = (label.strip() or patterns.strip() or mime.strip(), rules)
    return groups


def selection(GLib, mode, groups, response, result):
    if response != 0:
        return CANCELLED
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


def portal_picker(request):
    try:
        from gi.repository import GLib, Gio
    except ImportError as exc:
        raise PortalUnavailable from exc
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    except GLib.Error as exc:
        raise PortalUnavailable from exc
    bus.set_exit_on_close(False)
    mode = request["mode"]
    groups = filter_groups(request)
    token = "puffin_" + secrets.token_hex(16)
    opts = {"handle_token": GLib.Variant("s", token),
            "modal": GLib.Variant("b", True),
            "current_folder": GLib.Variant("ay", os.fsencode(request["folder"]) + b"\0")}
    save = mode == "save"
    if save and request["name"]:
        opts["current_name"] = GLib.Variant("s", request["name"])
    if not save:
        opts["multiple"] = GLib.Variant("b", mode == "multiple")
        opts["directory"] = GLib.Variant("b", mode == "folder")
    if groups:
        choices = list(groups.values())
        opts["filters"] = GLib.Variant("a(sa(us))", choices)
        opts["current_filter"] = GLib.Variant("(sa(us))", choices[0])
    loop = GLib.MainLoop()
    reply = None
    request_open = False

    def complete(value):
        nonlocal reply
        reply = value
        loop.quit()
        return False

    def response(_bus, _sender, path, _interface, _signal, params):
        nonlocal request_open
        if path != handle:
            return
        request_open = False
        complete(selection(GLib, mode, groups, *params.unpack()))

    # Subscribe before OpenFile so a backend that replies immediately cannot
    # race the subscription. Only accept the handle returned to this caller.
    bus.signal_subscribe(DESKTOP, REQUEST, "Response", None, None,
                         Gio.DBusSignalFlags.NONE, response)
    method = "SaveFile" if save else "OpenFile"
    params = GLib.Variant("(ssa{sv})", ("", request["title"], opts))
    try:
        handle, = bus.call_sync(DESKTOP, PORTAL, CHOOSER, method, params,
                                GLib.VariantType.new("(o)"), Gio.DBusCallFlags.NONE,
                                8000, None).unpack()
    except GLib.Error as exc:
        if Gio.DBusError.get_remote_error(exc) in (
                "org.freedesktop.DBus.Error.ServiceUnknown",
                "org.freedesktop.DBus.Error.NameHasNoOwner",
                "org.freedesktop.DBus.Error.UnknownInterface",
                "org.freedesktop.DBus.Error.UnknownMethod",
                "org.freedesktop.DBus.Error.Spawn.ChildExited",
                "org.freedesktop.DBus.Error.Spawn.ExecFailed"):
            raise PortalUnavailable from exc
        return error("Couldn’t open the desktop file picker.")
    request_open = True
    unavailable = error("Lost contact with the desktop file picker.")

    def vanished(*_):
        if request_open:
            complete(unavailable)

    bus.connect("closed", vanished)
    Gio.bus_watch_name_on_connection(bus, DESKTOP, Gio.BusNameWatcherFlags.NONE, None, vanished)
    watch_close(GLib, lambda: complete(CANCELLED))
    try:
        loop.run()
        return reply
    finally:
        if request_open and not bus.is_closed():
            try:
                bus.call_sync(DESKTOP, handle, REQUEST, "Close", None, None,
                              Gio.DBusCallFlags.NO_AUTO_START, 1000, None)
            except GLib.Error:
                pass


def watch_close(GLib, close):
    for signum in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        GLib.unix_signal_add(GLib.PRIORITY_HIGH, signum, close)
    GLib.io_add_watch(1, GLib.PRIORITY_HIGH, GLib.IO_ERR | GLib.IO_HUP | GLib.IO_NVAL,
                     lambda *_: close())


def gtk_picker(request):
    # WSLg and some Linux sessions have no FileChooser portal. Use the
    # standard GTK chooser on the same private Wayland display.
    os.environ["GTK_USE_PORTAL"] = "0"
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk, GLib
    except (ImportError, ValueError):
        return error("The Linux file picker is unavailable. Install the desktop’s file chooser portal or GTK 3.")
    if not Gtk.init_check()[0]:
        return error("Couldn’t open the Linux file picker on this display.")
    Gtk.Settings.get_default().set_property("gtk-dialogs-use-header", False)
    mode = request["mode"]
    actions = Gtk.FileChooserAction
    action = {"folder": actions.SELECT_FOLDER, "save": actions.SAVE}.get(mode, actions.OPEN)
    dialog = Gtk.FileChooserNative.new(request["title"], None, action, None, None)
    dialog.set_local_only(True)
    dialog.set_select_multiple(mode == "multiple")
    dialog.set_current_folder(request["folder"])
    if mode == "save":
        dialog.set_do_overwrite_confirmation(True)
        if request["name"]:
            dialog.set_current_name(request["name"])
    elif mode != "folder" and request["name"]:
        dialog.set_filename(os.path.join(request["folder"], request["name"]))
    groups = filter_groups(request)
    filters = {}
    for index, (label, rules) in groups.items():
        file_filter = Gtk.FileFilter()
        file_filter.set_name(label)
        for kind, rule in rules:
            if kind == 0:
                file_filter.add_pattern(rule)
            else:
                file_filter.add_mime_type(rule)
        dialog.add_filter(file_filter)
        filters[file_filter] = index
    if filters:
        dialog.set_filter(next(iter(filters)))
    reply = CANCELLED
    loop = GLib.MainLoop()

    def close():
        loop.quit()
        return False

    def respond(_dialog, status):
        nonlocal reply
        if status == Gtk.ResponseType.ACCEPT:
            paths = dialog.get_filenames()
            reply = {"status": "ok", "paths": paths}
            current = filters.get(dialog.get_filter())
            if current is not None:
                reply["current_filter"] = current
        close()

    dialog.connect("response", respond)
    watch_close(GLib, close)
    try:
        dialog.show()
        loop.run()
        return reply
    finally:
        dialog.destroy()


@contextmanager
def private_bus():
    # Activated desktop services can write to stdout. Give D-Bus a separate
    # address pipe so only the chooser's JSON ever reaches the game.
    read_fd, write_fd = os.pipe()
    daemon = None
    # The bridge passes a config that makes the host Secret Service fail fast.
    config = os.environ.pop("PUFFIN_BUS_CONFIG", "--session")
    if not config.startswith("--config-file=/"):
        config = "--session"
    with os.fdopen(read_fd, encoding="ascii") as address:
        try:
            daemon = subprocess.Popen(
                ["/usr/bin/dbus-daemon", config, "--nofork", f"--print-address={write_fd}"],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                pass_fds=(write_fd,))
        except OSError:
            pass
        finally:
            os.close(write_fd)
        try:
            if daemon and select.select([address], [], [], 3)[0]:
                yield address.readline(4096).strip()
            else:
                yield ""
        finally:
            if daemon and daemon.poll() is None:
                daemon.terminate()
                try:
                    daemon.wait(timeout=1)
                except subprocess.TimeoutExpired:
                    daemon.kill()
                    daemon.wait()


def main():
    try:
        raw = sys.stdin.buffer.read()
        if not raw:
            return CANCELLED
        request = json.loads(raw)
        with private_bus() as address:
            if address:
                os.environ["DBUS_SESSION_BUS_ADDRESS"] = address
                try:
                    return portal_picker(request)
                except PortalUnavailable:
                    pass
            return gtk_picker(request)
    except (OSError, TypeError, ValueError, KeyError):
        return error("Couldn’t complete the system file picker request.")


if __name__ == "__main__":
    try:
        print(json.dumps(main()), flush=True)
    except BrokenPipeError:
        pass
