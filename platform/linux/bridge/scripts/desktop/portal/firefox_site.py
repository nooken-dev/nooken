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


def firefox_window_document(bus, app_pid, title, size):
    """Classify a selected Firefox document and optionally locate its native video."""
    import time

    from gi.repository import Gio, GLib

    dbus = "org.freedesktop.DBus"
    accessible = "org.a11y.atspi.Accessible"
    component = "org.a11y.atspi.Component"
    document_interface = "org.a11y.atspi.Document"
    root = "/org/a11y/atspi/accessible/"
    showing_state = 1 << 25  # ATSPI_STATE_SHOWING
    window_coords = 1  # ATSPI_COORD_TYPE_WINDOW
    errors = (GLib.Error, TimeoutError, TypeError, ValueError, AttributeError, OverflowError)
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

    def node(reference):
        peer, path = reference
        if peer != owner or not path.startswith(root) or not path[len(root):].isdigit():
            raise ValueError
        return path

    def children(path):
        nodes = call(owner, path, accessible, "GetChildren", "a(so)")
        if len(nodes) > 128:
            raise ValueError
        return [node(ref) for ref in nodes]

    def prop(path, name):
        return call(owner, path, dbus + ".Properties", "Get", "v",
                    GLib.Variant("(ss)", (accessible, name)))

    def attrs(path):
        return call(owner, path, accessible, "GetAttributes", "a{ss}")

    def selected(path):
        return "deck-selected" in attrs(path).get("class", "").split()

    def showing(path):
        states = call(owner, path, accessible, "GetState", "au")
        return bool(states and states[0] & showing_state)

    def documents(browser):
        return [path for path in children(browser)
                if call(owner, path, accessible, "GetRoleName", "s") == "document web"]

    def document_url(path):
        return call(owner, path, document_interface, "GetAttributeValue", "s",
                    GLib.Variant("(s)", ("DocURL",)))

    def bounds(path):
        return call(owner, path, component, "GetExtents", "(iiii)",
                    GLib.Variant("(u)", (window_coords,)))

    def contains(outer, inner):
        x, y, w, h = outer
        left, top, width, height = inner
        return x <= left and y <= top and left + width <= x + w and top + height <= y + h

    def video_geometry(frame, browser, document):
        # On Wayland, Gecko can report a nonzero origin in window coordinates.
        # The compositor frame and native window must agree on the pixel size.
        window = bounds(frame)
        if window[2:] != tuple(size):
            return None

        # Limit native collection results so ambiguous players are discarded.
        # A native attribute match avoids retrieving page text.
        match_all = 1  # ATSPI_COLLECTION_MATCH_ALL
        canonical = 1  # ATSPI_COLLECTION_SORT_ORDER_CANONICAL
        rule = ([0, 0], match_all, {"tag": "video"}, match_all,
                [0] * 4, match_all, [], match_all, False)
        (candidate,) = call(owner, document, "org.a11y.atspi.Collection", "GetMatches", "a(so)",
                            GLib.Variant("((aiia{ss}iaiiasib)uib)", (rule, canonical, 2, True)))
        video = node(candidate)
        if not showing(video) or "html5-main-video" not in attrs(video).get("class", "").split():
            return None

        rect = bounds(video)
        x, y, width, height = rect
        if (width < 3 or height < 3
                or not all(contains(outer, rect) for outer in (window, bounds(browser), bounds(document)))):
            return None

        ancestor = video
        for _ in range(24):
            ancestor = node(prop(ancestor, "Parent"))
            if ancestor == document:
                break
            if document_interface in call(owner, ancestor, accessible, "GetInterfaces", "as"):
                return None
            clip = bounds(ancestor)
            if clip[2] > 0 and clip[3] > 0 and not contains(clip, rect):
                return None
        else:
            return None

        # Extents alone still include the clipped portions of a native video.
        # Hit near each corner and at the center without reading the hit objects.
        right, bottom = x + width - 1, y + height - 1
        for point in ((x + 1, y + 1), (right, y + 1), (x + 1, bottom), (right, bottom),
                      (x + width // 2, y + height // 2)):
            hit = node(call(owner, document, component, "GetAccessibleAtPoint", "(so)",
                            GLib.Variant("(iiu)", (*point, window_coords))))
            for _ in range(8):
                if hit == video:
                    break
                if hit == document:
                    return None
                hit = node(prop(hit, "Parent"))
            else:
                return None
        if bounds(frame) != window or bounds(video) != rect or not showing(video):
            return None
        return ((x - window[0]) / size[0], (y - window[1]) / size[1],
                width / size[0], height / size[1])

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
                frames = children(root + "root")
            except GLib.Error:
                continue
            break
        else:
            return None

        (frame,) = [path for path in frames if prop(path, "Name") == title and attrs(path).get("id") == "main-window"]
        (panels,) = [path for path in children(frame) if attrs(path).get("id") == "tabbrowser-tabpanels"]
        (panel,) = [path for path in children(panels) if selected(path)]
        # Gecko can keep a hidden, preloaded New Tab browser in this panel.
        (browser,) = [path for path in children(panel) if attrs(path).get("tag") == "browser" and showing(path)]
        (document,) = documents(browser)
        # Receive the committed top-level URI, including while the address bar is hidden or edited.
        url = document_url(document)
        site = firefox_site_url(url)
        if site is None or not selected(panel) or prop(frame, "Name") != title:
            return None
        video = site == "youtube" and sandbox_video_url(url)
    except errors:
        return None

    rect = None
    if video:
        try:
            rect = video_geometry(frame, browser, document)
            if rect is not None and (prop(frame, "Name") != title or not selected(panel) or not showing(browser)
                                     or documents(browser) != [document] or document_url(document) != url):
                return None
        except errors:
            rect = None
    return site, video, rect
