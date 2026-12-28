extends RefCounted
## Install commands use a catalog slug. Community links use a publisher and plugin ID.
const API := "https://dashboard.nooken.dev/api/v1/plugins"
const COMMUNITY_API := "https://dashboard.nooken.dev/api/v1/community"
const SITE := "https://plugins.nooken.dev/"
const COMMAND := "nooken plugin install "
const PROTOCOL := "nooken://install/"
const Links := preload("res://features/board/cards.gd")
const Release := preload("res://runtime/release_version.gd")


static func valid_slug(value: Variant) -> bool:
    return value is String and value.length() <= 200 and RegEx.create_from_string("^[a-z0-9][a-z0-9._-]*\\z").search(value) != null


static func valid_community_path(value: Variant) -> bool:
    return value is String and value.length() <= 240 and value.get_slice("/", 1).length() <= 200 \
        and RegEx.create_from_string("^[a-z0-9][a-z0-9-]{0,38}/[a-z0-9][a-z0-9_-]*(?:\\.[a-z0-9][a-z0-9_-]*)*\\z").search(value) != null


static func detail_url(key: String) -> String:
    if valid_slug(key): return API + "/" + key
    if valid_community_path(key): return COMMUNITY_API + "/" + key
    return ""


static func parse(value: String) -> String:
    if value.length() > 2048: return ""
    var text := value.strip_edges()
    for prefix: String in [COMMAND, PROTOCOL]:
        if text.begins_with(prefix):
            var slug := text.trim_prefix(prefix)
            return slug if valid_slug(slug) else ""
    if not text.begins_with(SITE): return ""
    var path := text.trim_prefix(SITE)
    var page := path.get_slice("#", 0).get_slice("?", 0)
    var community := page.trim_suffix("/").to_lower()
    var localized := page.begins_with("zh/") or page.begins_with("pt/")
    if valid_community_path(community) and not (localized and page.ends_with("/")):
        return community
    if localized: path = path.substr(3)
    if path.begins_with("plugin/?slug="):
        path = path.trim_prefix("plugin/?slug=")
    else:
        path = path.trim_suffix("/")
    return path if valid_slug(path) else ""


static func website(item: Dictionary) -> String:
    if valid_community_path(item.get("community_path")): return SITE + item.community_path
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
