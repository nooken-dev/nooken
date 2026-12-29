extends RefCounted
## Install commands use a catalog slug. Community links use a publisher and plugin ID.
const API := "https://dashboard.nooken.dev/api/v1/plugins"
const COMMUNITY_API := "https://dashboard.nooken.dev/api/v1/community"
const SITE := "https://plugins.nooken.dev/"
const COMMAND := "nooken plugin install "
const PROTOCOL := "nooken://install/"
const GITHUB := "https://github.com/"
const Links := preload("res://features/board/cards.gd")
const Release := preload("res://runtime/release_version.gd")
const Package := preload("res://plugins/host/package.gd")


static func valid_slug(value: Variant) -> bool:
    return value is String and value.length() <= 200 and RegEx.create_from_string("^[a-z0-9][a-z0-9._-]*\\z").search(value) != null


static func valid_community_path(value: Variant) -> bool:
    return value is String and value.length() <= 240 and value.get_slice("/", 1).length() <= 200 \
        and RegEx.create_from_string("^[a-z0-9][a-z0-9-]{0,38}/[a-z0-9][a-z0-9_-]*(?:\\.[a-z0-9][a-z0-9_-]*)*\\z").search(value) != null


static func detail_url(key: String) -> String:
    if valid_slug(key): return API + "/" + key
    if valid_community_path(key): return COMMUNITY_API + "/" + key
    return ""


## Explicit input only. Ordinary GitHub links must never trigger clipboard monitoring.
static func github_repository(value: String) -> String:
    if value.length() > 2048: return ""
    var url := value.strip_edges().to_lower()
    if not url.begins_with(GITHUB) or url != url.strip_escapes(): return ""
    var path := url.trim_prefix(GITHUB).get_slice("#", 0).get_slice("?", 0).trim_suffix("/").trim_suffix(".git")
    return path if valid_community_path(path) else ""


static func github_item(repo: String, raw: Dictionary) -> Dictionary:
    var manifest := Package.repository_manifest(raw, repo)
    if manifest.has("error"): return manifest
    var url: Variant = raw.get("package_url")
    var prefix := GITHUB + repo + "/releases/download/"
    var release := RegEx.create_from_string("^[a-zA-Z0-9_-][a-zA-Z0-9._+-]*/[a-zA-Z0-9_-][a-zA-Z0-9._+-]*\\.zip\\z")
    if not url is String or url.length() > 2048 or not url.to_lower().begins_with(prefix) or not release.search(url.substr(prefix.length())):
        return {"error": L10n.text("Set package_url in plugin.json to a ZIP release in this GitHub repository.")}
    return {"type": "external", "source_url": GITHUB + repo, "download_url": prefix + url.substr(prefix.length()),
        "manifest_id": manifest.id, "publisher": "GitHub · " + repo, "permissions": Package.access(manifest),
        "name": manifest.name, "version": manifest.version, "description": manifest.description,
        "minimum_game_version": manifest.min_game_version}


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
    if installed.get("blocked", false): return installed.error
    if installed.get("bundled", false): return ""
    if item.get("minimum_game_version") != null:
        var error := Release.minimum_error(item.minimum_game_version)
        if error: return error
    if item.type == "source":
        return L10n.text("This extension isn’t included in this build of Nooken.")
    var url: Variant = item.get("download_url")
    if not url is String or not url.begins_with("https://") or not Links.bookmark_url_ok(url):
        return L10n.text("The publisher hasn’t provided an installable ZIP.")
    return ""
