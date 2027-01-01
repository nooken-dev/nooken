"""Read the selected Firefox document from this application's private accessibility bus."""


def firefox_youtube_url(url):
    from urllib.parse import urlsplit

    if not isinstance(url, str) or not url:
        return None
    if len(url) > 8192 or any(ch.isspace() or ch < " " or ch in "\\\x7f" for ch in url):
        return False
    try:
        target = urlsplit(url)
        return (target.scheme == "https" and target.username is None and target.password is None
                and target.port in (None, 443)
                and target.hostname in ("youtube.com", "www.youtube.com", "m.youtube.com"))
    except ValueError:
        return False


def firefox_window_youtube(bus, app_pid, title):
    """Return a site flag only for a uniquely identified native Firefox window."""
    import time

    from gi.repository import Gio, GLib

    dbus = "org.freedesktop.DBus"
    accessible = "org.a11y.atspi.Accessible"
    root = "/org/a11y/atspi/accessible/"
    deadline = time.monotonic() + .25

    def call(name, path, interface, method, reply, params=None):
        remaining = int((deadline - time.monotonic()) * 1000)
        if remaining <= 0:
            raise TimeoutError
        result = bus.call_sync(name, path, interface, method, params,
                               GLib.VariantType.new("(" + reply + ")"),
                               Gio.DBusCallFlags.NO_AUTO_START, remaining, None)
        if result.get_size() > 65536:
            raise ValueError
        return result.unpack()[0]

    def daemon(method, reply, params=None):
        return call(dbus, "/org/freedesktop/DBus", dbus, method, reply, params)

    def children(path):
        nodes = call(owner, path, accessible, "GetChildren", "a(so)")
        if len(nodes) > 128:
            raise ValueError
        for peer, child in nodes:
            if peer != owner or not child.startswith(root) or not child[len(root):].isdigit():
                raise ValueError
            yield child

    def attrs(path):
        return call(owner, path, accessible, "GetAttributes", "a{ss}")

    def caption(path):
        return call(owner, path, dbus + ".Properties", "Get", "v",
                    GLib.Variant("(ss)", (accessible, "Name")))

    def selected(path):
        return "deck-selected" in attrs(path).get("class", "").split()

    try:
        peers = daemon("ListNames", "as")
        if len(peers) > 128:
            return None
        for owner in peers:
            if not Gio.dbus_is_unique_name(owner):
                continue
            if daemon("GetConnectionUnixProcessID", "u", GLib.Variant("(s)", (owner,))) != app_pid:
                continue
            try:
                frames = list(children(root + "root"))
            except GLib.Error:
                continue
            break
        else:
            return None

        (frame,) = [path for path in frames if caption(path) == title and attrs(path).get("id") == "main-window"]
        (panels,) = [path for path in children(frame) if attrs(path).get("id") == "tabbrowser-tabpanels"]
        (panel,) = [path for path in children(panels) if selected(path)]
        (browser,) = [path for path in children(panel) if attrs(path).get("tag") == "browser"]
        (document,) = [path for path in children(browser)
                       if call(owner, path, accessible, "GetRoleName", "s") == "document web"]
        # Receive the committed top-level URI, even when the address bar is
        # hidden or the player is typing. Do not descend into the web document.
        url = call(owner, document, "org.a11y.atspi.Document", "GetAttributeValue", "s",
                   GLib.Variant("(s)", ("DocURL",)))
        if selected(panel) and caption(frame) == title:
            return firefox_youtube_url(url)
    except (GLib.Error, TimeoutError, TypeError, ValueError, AttributeError):
        pass
    return None
