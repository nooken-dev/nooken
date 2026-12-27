extends RefCounted
## Only a catalog slug crosses the clipboard, command line and URL boundaries.
const API := "https://dashboard.nooken.dev/api/v1/plugins"
const SITE := "https://plugins.nooken.dev/"
const COMMAND := "nooken plugin install "
const PROTOCOL := "nooken://install/"
const Links := preload("res://features/board/cards.gd")
const Release := preload("res://runtime/release_version.gd")


static func valid_slug(value: Variant) -> bool:
    return value is String and value.length() <= 200 and RegEx.create_from_string("^[a-z0-9][a-z0-9._-]*\\z").search(value) != null


static func parse(value: String) -> String:
    if value.length() > 256: return ""
    var text := value.strip_edges()
    for prefix: String in [COMMAND, PROTOCOL]:
        if text.begins_with(prefix):
            var slug := text.trim_prefix(prefix)
            return slug if valid_slug(slug) else ""
    if not text.begins_with(SITE): return ""
    var path := text.trim_prefix(SITE).trim_prefix("zh/").trim_prefix("pt/")
    if path.begins_with("plugin/?slug="):
        path = path.trim_prefix("plugin/?slug=")
    else:
        path = path.trim_suffix("/")
    return path if valid_slug(path) else ""


static func website(item: Dictionary) -> String:
    if item.type == "external": return SITE + "plugin/?slug=" + item.slug
    return SITE + item.slug + "/"


static func valid_entry(item: Variant) -> bool:
    if not item is Dictionary or not valid_slug(item.get("slug")): return false
    if item.get("type") not in ["zip", "source", "external"]: return false
    for key: String in ["name", "description", "manifest_id", "publisher", "source_url", "version"]:
        var field: Variant = item.get(key)
        if not field is String or field.length() > 2048 or (key != "description" and field.strip_edges().is_empty()):
            return false
    var permissions: Variant = item.get("permissions")
    return permissions is Array and permissions.all(func(p): return p is String)


static func problem(item: Dictionary, installed: Dictionary) -> String:
    if item.get("minimum_game_version") != null:
        var error := Release.minimum_error(item.minimum_game_version)
        if error: return error
    if installed.get("blocked", false): return installed.error
    if installed.get("bundled", false): return ""
    if item.type == "source":
        return L10n.text("This extension isn’t included in this build of Nooken.")
    var url: Variant = item.get("download_url")
    if not url is String or not url.begins_with("https://") or not Links.bookmark_url_ok(url):
        return L10n.text("The publisher hasn’t provided an installable ZIP.")
    return ""
