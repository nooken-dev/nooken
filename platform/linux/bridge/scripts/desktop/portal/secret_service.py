"""The player's own keyring on a nested app's private session bus.

Each app gets a private bus. Its standard activation file would start a second
gnome-keyring-daemon there, which waits on the player's daemon and never claims
the name. libsecret callers then block for 25 s or more and cannot save sign-ins,
so T3 Code, the GitHub CLI and git credential helpers forget their accounts on
every launch. The supervisor claims the name before the app starts and relays
each call to the player's session keyring. Without one, calls fail at once and
apps fall back to their own storage.
"""

SECRETS = "org.freedesktop.secrets"
BUS = ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus")
UNAVAILABLE = "org.freedesktop.DBus.Error.ServiceUnknown"
STARTUP_GRACE_US = 2_000_000


def host_keyring_address(environ):
    # Only the player's own session bus. Never follow a forwarded address.
    if environ.pop("NOOKEN_APP_KEYRING", "0") != "1" or any(
            environ.get(key) for key in ("NOOKEN_QA_PROFILES", "NOOKEN_WORKSPACE_QA", "NOOKEN_WAYLAND_QA")):
        return None
    runtime = environ.get("XDG_RUNTIME_DIR", "")
    if not os.path.isabs(runtime):
        return None
    path = os.path.join(runtime, "bus")
    try:
        metadata = os.lstat(path)
    except OSError:
        return None
    if not stat.S_ISSOCK(metadata.st_mode) or metadata.st_uid != os.getuid():
        return None
    return "unix:path=" + Gio.dbus_address_escape_value(path)


class SecretService:
    def __init__(self, address, host_address):
        flags = Gio.DBusConnectionFlags
        connect = flags.AUTHENTICATION_CLIENT | flags.MESSAGE_BUS_CONNECTION
        self.host = self.owner = self.signals = self.watch = None
        self.app = Gio.DBusConnection.new_for_address_sync(address, connect, None, None)
        self.app.set_exit_on_close(False)
        self.unique = self.app.get_unique_name()
        self.startup_deadline = GLib.get_monotonic_time() + STARTUP_GRACE_US
        if host_address:
            try:
                self.host = Gio.DBusConnection.new_for_address_sync(host_address, connect, None, None)
                self.host.set_exit_on_close(False)
                # A socket-activated keyring starts on the first call, as it
                # would on the player's desktop.
                self.watch = Gio.bus_watch_name_on_connection(
                    self.host, SECRETS, Gio.BusNameWatcherFlags.AUTO_START, self.appeared, self.vanished)
            except GLib.Error:
                self.host = None
        self.filter = self.app.add_filter(self.incoming)
        # DO_NOT_QUEUE: never wait behind an activated daemon.
        try:
            owned = self.app.call_sync(
                *BUS, "RequestName", GLib.Variant("(su)", (SECRETS, 4)), GLib.VariantType.new("(u)"),
                Gio.DBusCallFlags.NO_AUTO_START, 2000, None).unpack()[0]
        except GLib.Error:
            self.close()
            raise
        if owned != 1:
            self.close()
            raise RuntimeError("The app bus already has a Secret Service")

    @property
    def relaying(self):
        return self.host is not None and not self.host.is_closed()

    def incoming(self, _connection, message, incoming):
        # GDBus calls filters on its worker thread. Relay from the main loop.
        if (not incoming or message.get_message_type() != Gio.DBusMessageType.METHOD_CALL
                or message.get_destination() not in (SECRETS, self.unique)):
            return message
        GLib.idle_add(self.relay, message.copy())
        return None

    def relay(self, call):
        quiet = bool(call.get_flags() & Gio.DBusMessageFlags.NO_REPLY_EXPECTED)
        if self.relaying and self.owner is None and GLib.get_monotonic_time() < self.startup_deadline:
            GLib.timeout_add(40, self.relay, call)
            return False
        if not self.relaying or self.owner is None:
            if not quiet:
                self.fail(call, UNAVAILABLE, "No keyring is running for this player")
            return False
        out = Gio.DBusMessage.new_method_call(self.owner, call.get_path(), call.get_interface(), call.get_member())
        body = call.get_body()
        if body is not None:
            out.set_body(body)
        descriptors = call.get_unix_fd_list()
        if descriptors is not None:
            out.set_unix_fd_list(descriptors)
        out.set_flags(call.get_flags())
        try:
            if quiet:
                self.host.send_message(out, Gio.DBusSendMessageFlags.NONE)
            else:
                self.host.send_message_with_reply(out, Gio.DBusSendMessageFlags.NONE, -1, None,
                                                  self.replied, call)
        except GLib.Error as error:
            if not quiet:
                self.fail(call, UNAVAILABLE, error.message)
        return False

    def replied(self, host, result, call):
        try:
            reply = host.send_message_with_reply_finish(result)
        except GLib.Error as error:
            self.fail(call, "org.freedesktop.DBus.Error.NoReply", error.message)
            return
        body = reply.get_body()
        if reply.get_message_type() == Gio.DBusMessageType.ERROR:
            text = body.unpack()[0] if body is not None and body.get_type_string().startswith("(s") else ""
            self.fail(call, reply.get_error_name() or "org.freedesktop.DBus.Error.Failed", text)
            return
        out = Gio.DBusMessage.new_method_reply(call)
        if body is not None:
            out.set_body(body)
        descriptors = reply.get_unix_fd_list()
        if descriptors is not None:
            out.set_unix_fd_list(descriptors)
        self.send(out)

    def fail(self, call, name, text):
        self.send(Gio.DBusMessage.new_method_error_literal(call, name, text or name))

    def send(self, message):
        try:
            self.app.send_message(message, Gio.DBusSendMessageFlags.NONE)
        except GLib.Error:
            pass  # The app closed its connection.

    def appeared(self, host, _name, owner):
        self.unsubscribe()
        self.owner = owner
        # Prompts finish with a signal from the same daemon.
        self.signals = host.signal_subscribe(owner, None, None, None, None,
                                             Gio.DBusSignalFlags.NONE, self.signal)

    def vanished(self, *_):
        if self.owner is not None:
            # Give a keyring that restarts the same grace as one starting up.
            self.startup_deadline = GLib.get_monotonic_time() + STARTUP_GRACE_US
        else:
            # The watcher reports the name missing only after the player's bus
            # has failed to start a keyring. Waiting longer cannot help.
            self.startup_deadline = 0
        self.unsubscribe()

    def unsubscribe(self):
        if self.signals is not None and self.host is not None:
            self.host.signal_unsubscribe(self.signals)
        self.signals = self.owner = None

    def signal(self, _host, sender, path, interface, member, parameters):
        if sender != self.owner:
            return
        try:
            self.app.emit_signal(None, path, interface, member, parameters)
        except GLib.Error:
            pass

    def close(self):
        self.unsubscribe()
        if self.watch is not None:
            Gio.bus_unwatch_name(self.watch)
            self.watch = None
        if self.filter is not None:
            self.app.remove_filter(self.filter)
            self.filter = None
        for bus in (self.app, self.host):
            if bus is not None and not bus.is_closed():
                bus.close_sync(None)
