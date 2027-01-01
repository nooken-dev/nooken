"""Read the selected Firefox document from this application's private accessibility bus."""

from urllib.parse import parse_qs, urlsplit

YOUTUBE_HOSTS = ("youtube.com", "www.youtube.com", "m.youtube.com")
SANDBOX_VIDEO_ID = "HyHNuVaZJ-k"


def firefox_https_url(url):
    if not isinstance(url, str) or not 0 < len(url) <= 8192:
        return None
    if any(ch.isspace() or ch < " " or ch in "\\\x7f" for ch in url):
        return None
    try:
        target = urlsplit(url)
        if (target.scheme == "https" and target.username is None and target.password is None
                and target.port in (None, 443)):
            return target
    except ValueError:
        pass
    return None


def firefox_site_url(url):
    if not isinstance(url, str) or not url:
        return None
    target = firefox_https_url(url)
    if target is not None:
        if target.hostname in YOUTUBE_HOSTS:
            return "youtube"
        if target.hostname == "mail.google.com":
            return "gmail"
    return ""


def sandbox_video_url(url):
    target = firefox_https_url(url)
    if target is None or target.hostname not in YOUTUBE_HOSTS or target.path != "/watch":
        return False
    try:
        return parse_qs(target.query, keep_blank_values=True, max_num_fields=64).get("v") == [SANDBOX_VIDEO_ID]
    except ValueError:
        return False


def firefox_band_playback(properties, confirmed=False):
    """Reduce a trusted Firefox MPRIS owner's sample to an animation cue."""
    status = properties.get("PlaybackStatus")
    if status not in ("Playing", "Paused"):
        return None
    metadata = properties.get("Metadata")
    if not isinstance(metadata, dict):
        return None
    source = metadata.get("xesam:url", "")
    if source != "":
        if not sandbox_video_url(source):
            return None
    else:
        # Older Firefox builds can omit the source URI. Title-only matches
        # need a confirmed document or an uninterrupted match on this owner.
        if not confirmed:
            return None
        title = metadata.get("xesam:title")
        if not isinstance(title, str) or len(title) > 128:
            return None
        title = " ".join(title.casefold().split())
        artists = metadata.get("xesam:artist", [])
        official_title = "gorillaz - feel good inc. (official video)"
        full_title = title == official_title and artists in ([], [""], ["Gorillaz"])
        titled_by_artist = title == "feel good inc." and artists == ["Gorillaz"]
        if not (full_title or titled_by_artist):
            return None

    sample = {"state": status.lower()}
    position = properties.get("Position")
    length = metadata.get("mpris:length")
    if type(position) is int and 0 <= position <= 86_400_000_000:
        # Firefox can announce Paused and retain its media session at the end.
        if status == "Paused" and type(length) is int and 0 < length <= position:
            return {"state": "stopped"}
        sample["position"] = position / 1_000_000
    return sample


def firefox_window_document(bus, app_pid, title):
    """Classify the selected document for a uniquely identified native Firefox window."""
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
            site = firefox_site_url(url)
            if site is not None:
                return site, site == "youtube" and sandbox_video_url(url)
    except (GLib.Error, TimeoutError, TypeError, ValueError, AttributeError):
        pass
    return None
