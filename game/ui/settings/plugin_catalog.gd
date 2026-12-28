extends HTTPRequest
## A request belongs to one Settings page. Leaving the page cancels any pending download.
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Directory := preload("res://ui/menu_directory.gd")
const Catalog := preload("res://plugins/host/catalog.gd")
const Package := preload("res://plugins/host/package.gd")
const Links := preload("res://features/board/cards.gd")

var _app
var _box: VBoxContainer
var _directory: Directory
var _status: Label
var _sample: Callable
var _seen := {}
var _query := ""
var _cancel_loading: Button


func setup(options, params: Dictionary, sample: Callable) -> void:
    _app = options.app
    _sample = sample
    var browse: bool = _app.mode == "plugin_catalog"
    var title := L10n.text("Browse plugins") if browse else L10n.text("Review plugin")
    _box = options._book(title, "", "group").body
    _box.add_child(self)
    timeout = 15.0
    max_redirects = 0
    body_size_limit = 2 * 1024 * 1024
    if browse:
        _directory = Directory.new()
        _directory.setup(_box, L10n.text("Search plugins or paste an install command"), params)
        _query = _directory.search.text
        _directory.search.text_changed.connect(_search_changed)
        _directory.search.text_submitted.connect(_submit_command)
    _status = U.wrap(U.txt(_box, L10n.text("Loading plugins…"), U.SMALL, U.SOFT))
    _status.name = "CatalogStatus"
    if browse:
        _web_link(Layout.flow(_box), Catalog.SITE)
        _load_page(1)
    else:
        _cancel_loading = U.cancel(_box, L10n.text("Cancel"), _app.back)
        _cancel_loading.grab_focus()
        var slug: String = params.get("slug", "")
        var url := Catalog.detail_url(slug)
        if url: _fetch(url, _detail.bind(slug))
        else: _error(L10n.text("Invalid plugin link."))


func _search_changed(value: String) -> void:
    # A single typed letter can be a valid slug. Wait for Enter unless a command was pasted.
    var pasted := value.length() > _query.length() + 1
    _query = value
    if pasted: _submit_command(value)


func _submit_command(value: String) -> void:
    var slug := Catalog.parse(value)
    if slug:
        _app.args.filter = ""
        _review(slug)


func _review(slug: String) -> void:
    _app.open("plugin_install", {"slug": slug})


func _web_link(actions: Control, url: String) -> void:
    var link := U.secondary(actions, L10n.text("View on web"), _app.open.bind("browser", {"url": url}), "browser")
    link.name = "PluginWebsite"


func _fetch(url: String, done: Callable) -> void:
    if _sample.is_valid():
        done.call_deferred(_sample.call(url))
        return
    request_completed.connect(_received.bind(done), CONNECT_ONE_SHOT)
    if request(url, ["Accept: application/json"]) != OK: _unavailable()


func _active() -> bool:
    # A closing panel can still be in the tree while its exit animation plays.
    return is_inside_tree() and _app.ui.overlay.is_ancestor_of(self)


func _received(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray, done: Callable) -> void:
    if not _active(): return
    if result == RESULT_SUCCESS and code == 200:
        var response: Variant = JSON.parse_string(bytes.get_string_from_utf8())
        if response is Dictionary:
            done.call(response)
            return
    _unavailable()


func _load_page(page: int) -> void:
    _fetch(Catalog.API + "?per_page=100&page=" + str(page), _list.bind(page))


func _list(response: Dictionary, page: int) -> void:
    if not _active(): return
    if not response.get("data") is Array:
        _unavailable()
        return
    for item in response.data:
        if not Catalog.valid_entry(item) or _seen.has(item.slug): continue
        _seen[item.slug] = true
        var entry: Dictionary = _app.plugins.catalog_plugin(item)
        var summary := "%s · %s" % [item.publisher, item.description]
        var tile := _directory.entry(item.name, summary, _app.ui.badge(entry.get("badge", "group")),
            _review.bind(item.slug), " ".join([item.slug, item.manifest_id, item.get("category", "")]))
        tile.name = "Catalog_" + item.slug.validate_node_name()
    _directory.finish()
    var meta: Variant = response.get("meta")
    if meta is Dictionary and page < int(meta.get("last_page", 1)) and response.data.size() == 100:
        _load_page(page + 1)
    else:
        _status.hide()


func _detail(response: Dictionary, slug: String) -> void:
    if not _active(): return
    var item: Variant = response.get("data")
    if not Catalog.valid_entry(item) or (item.slug != slug and item.get("community_path") != slug):
        _unavailable()
        return
    _status.hide()
    _cancel_loading.hide()
    var installed: Dictionary = _app.plugins.catalog_plugin(item)
    var bundled: bool = installed.get("bundled", false)
    var problem := Catalog.problem(item, installed)
    var current: bool = not installed.is_empty() and (bundled or installed.version == item.version)
    var title := L10n.text("Install %s?") % item.name
    var detail := "%s · v%s\n%s" % [item.publisher, item.version, item.description]
    var access: Array = item.permissions
    var action := L10n.text("Install")
    if current:
        title = installed.name if installed.enabled else L10n.text("Enable %s?") % installed.name
        action = L10n.text("Open settings") if installed.enabled else L10n.text("Enable")
        access = installed.permissions
        if bundled: detail += "\n" + L10n.text("Included in this game · v%s") % installed.version
    elif not problem:
        if installed:
            title = L10n.text("Replace %s?") % installed.name
            action = L10n.text("Replace")
        detail += "\n" + L10n.text("Download from %s. Review the installed plugin before enabling it.") % Links.host(item.download_url)
    if access: detail += "\n" + L10n.text("Access · ") + ", ".join(access)
    if problem: detail += "\n" + problem
    var actions := Layout.confirmation(_box, title, detail, "PluginInstall")
    var cancel := U.cancel(actions, L10n.text("Cancel"), _app.back)
    cancel.name = "CancelPluginInstall"
    _web_link(actions, Catalog.website(item))
    if not problem:
        var button := U.primary(actions, action, Callable(), "right" if current else "download")
        button.name = "ConfirmPluginInstall"
        if current:
            button.pressed.connect(_enable.bind(installed, _app.plugins.installed_package_digest(installed.id)))
        else:
            var previous: String = _app.plugins.installed_package_digest(item.manifest_id)
            button.pressed.connect(_download.bind(item, previous, button))
    cancel.grab_focus()


func _enable(entry: Dictionary, previous: String) -> void:
    if _app.plugins.installed_package_digest(entry.id) != previous:
        _error(L10n.text("The installed plugin changed. Review it again."))
        return
    if not entry.enabled:
        var error: String = _app.plugins.set_enabled(entry.id, true)
        if error:
            _error(error)
            return
    _settings(entry.id, entry.name)


func _settings(id: String, title: String) -> void:
    # Replace the one-shot decision so Back cannot submit it again.
    _app._navigate("plugin_details", {"plugin": id, "title": L10n.text("%s settings") % title})


func _download(item: Dictionary, previous: String, button: Button) -> void:
    button.disabled = true
    _status.text = L10n.text("Downloading plugin…")
    _status.show()
    body_size_limit = Package.MAX_BYTES
    request_completed.connect(_downloaded.bind(item, previous), CONNECT_ONE_SHOT)
    if request(item.download_url) != OK: _download_failed()


func _downloaded(result: int, code: int, headers: PackedStringArray, bytes: PackedByteArray, item: Dictionary, previous: String) -> void:
    if not _active(): return
    # GitHub release URLs hand off to a signed asset URL. Never follow an arbitrary redirect.
    if code in [301, 302, 303, 307, 308] and item.download_url.begins_with("https://github.com/"):
        for header in headers:
            if not header.to_lower().begins_with("location:"): continue
            var target := header.substr(9).strip_edges()
            if target.begins_with("https://release-assets.githubusercontent.com/"):
                var asset := item.duplicate()
                asset.download_url = target
                request_completed.connect(_downloaded.bind(asset, previous), CONNECT_ONE_SHOT)
                if request(target) == OK: return
    if result != RESULT_SUCCESS or code != 200:
        _download_failed()
        return
    var error: String = _app.plugins.install_download(bytes, item, previous)
    if error: _error(error)
    else: _settings(item.manifest_id, item.name)


func _download_failed() -> void:
    _error(L10n.text("Couldn’t download the plugin. Check your connection and try again."))


func _unavailable() -> void:
    _error(L10n.text("Couldn’t load the plugin catalog. Check your connection and try again."))


func _error(message: String) -> void:
    _status.text = message
    _status.show()
    U.font_color(_status, &"settings.warning_text")
    var retry := U.secondary(Layout.flow(_box), L10n.text("Retry"), _app.open.bind(_app.mode, _app.args, false), "reload")
    retry.name = "RetryCatalog"
