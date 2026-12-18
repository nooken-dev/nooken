"""Select an audible tab on the hosted Chrome process's private session bus."""


def _chrome_playing_label(label):
    # Chrome exposes the same visible AlertIndicatorButton for muted tabs
    # and other alerts. Require its native playback suffix as well. Unknown
    # translations or layouts simply leave the browser on its current tab.
    import re

    tail = " ".join(label[-180:].split()).replace(" – ", " - ")
    tail = re.sub(r" - (?:(?:High )?[Mm]emory usage|内存用量高?|高?記憶體用量) - [\d., ]+\w+$", "", tail)
    return tail.endswith((" - Audio playing", " - 正在播放音频", " - 音訊播放中"))


def focus_chrome_tab(bus, app_pid):
    """Called only for a playing Chrome MPRIS owner, off the portal loop."""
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
        if len(nodes) > 64:
            raise ValueError
        for name, child in nodes:
            if name != owner or not child.startswith(root) or not child[len(root):].isdigit():
                raise ValueError
            yield child, call(owner, child, accessible, "GetAttributes", "a{ss}")

    def has_indicator(tab):
        for button, attrs in children(tab):
            if attrs.get("class") == "AlertIndicatorButton" and attrs.get("hidden") != "true":
                state = call(owner, button, accessible, "GetState", "au")
                return state and state[0] & (1 << 25)  # ATSPI_STATE_SHOWING
        return False

    try:
        # Chrome has separate accessibility and MPRIS connections. Match
        # their process, never a desktop registry, an app name or a title.
        for owner in daemon("ListNames", "as"):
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
            return False

        # Only descend through Chrome's native tab strip. In particular,
        # never follow a WebView or inspect a document's accessibility tree.
        route = ({"BrowserRootView"}, {"NonClientView"}, {"BrowserFrameViewLinux"},
                 {"BrowserView"}, {"HorizontalTabStripRegionViewOld", "HorizontalTabStripRegionView",
                                   "TabStripRegionView"}, {"TabStrip"}, {"TabContainer"})
        nodes = frames
        for allowed in route:
            node, = [path for path, attrs in nodes if attrs.get("class") in allowed]
            nodes = children(node)
        # Read the native label only for a single candidate. The label
        # stays local and is never included in playback state or logs.
        candidates = [tab for tab, attrs in nodes if attrs.get("class") == "Tab" and has_indicator(tab)]
        if len(candidates) != 1:
            return False
        tab = candidates[0]
        if call(owner, tab, accessible, "GetRoleName", "s") != "page tab":
            return False
        if not _chrome_playing_label(call(owner, tab, dbus + ".Properties", "Get", "v",
                                          GLib.Variant("(ss)", (accessible, "Name")))):
            return False
        return call(owner, tab, "org.a11y.atspi.Action", "DoAction", "b", GLib.Variant("(i)", (0,)))
    except (GLib.Error, TimeoutError, TypeError, ValueError, AttributeError):
        return False
