extends HTTPRequest
## A request belongs to one Settings page. Leaving the page cancels any pending download.
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Directory := preload("res://ui/settings/plugin_catalog_directory.gd")
const Art := preload("res://ui/settings/plugin_catalog_art.gd")
const Catalog := preload("res://plugins/host/catalog.gd")
const Package := preload("res://plugins/host/package.gd")
const Links := preload("res://features/board/cards.gd")

var _app
var _box: VBoxContainer
var _directory: Directory
var _art: Art
var _status: Label
var _sample: Callable
var _seen := {}
var _repository := ""
var _reviewed := {}
var _cancel_loading: Button
var _decision: VBoxContainer
var _provisioning := ""


func setup(options, params: Dictionary, sample: Callable, local_review := {}) -> void:
    _app = options.app
    _app.screen_change.connect(_review_left)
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
        _directory.setup(_box, L10n.text("Search plugins or paste a GitHub URL or install command"),
            params, options.plugin_settings.submit_install)
        _art = Art.new()
        _art.sample = sample
        add_child(_art)
    _status = U.wrap(U.txt(_box, L10n.text("Loading plugins…"), U.SMALL, U.SOFT))
    _status.name = "CatalogStatus"
    if browse:
        _web_link(Layout.flow(_box), Catalog.SITE)
        _load_page(1)
    else:
        _cancel_loading = U.cancel(_box, L10n.text("Cancel"), _app.back)
        _cancel_loading.grab_focus()
        if params.get("local_review", false):
            if local_review.is_empty():
                _error(L10n.text("Choose the plugin ZIP again to review it."), false)
            else:
                _review_companion(local_review)
            return
        if params.has("github"):
            _repository = Catalog.github_repository(params.github)
            if not _repository:
                _error(L10n.text("Paste a repository URL like https://github.com/owner/repo."), false)
                return
            _status.text = L10n.text("Checking plugin.json on GitHub…")
            body_size_limit = 64 * 1024
            _fetch("https://raw.githubusercontent.com/%s/HEAD/plugin.json" % _repository, _github)
            return
        var slug: String = params.get("slug", "")
        var url := Catalog.detail_url(slug)
        if url: _fetch(url, _detail.bind(slug))
        else: _error(L10n.text("Invalid plugin link."))


func _github(raw: Dictionary) -> void:
    if not _active(): return
    var item := Catalog.github_item(_repository, raw)
    if item.has("error"):
        _error(item.error)
        return
    _reviewed = raw
    _confirm(item, item.source_url)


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
        var response := JSON.new()
        if response.parse(bytes.get_string_from_utf8()) == OK and response.data is Dictionary:
            done.call(response.data)
            return
        if _repository:
            _error(L10n.text("plugin.json needs a JSON object."))
            return
    if _repository and code == 404:
        _error(L10n.text("No plugin.json found. Check that the repository is public and has the file at its root."))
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
        _art.show_thumbnail(tile.get_node("Line/Artwork"), item.get("thumbnail_url"))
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
    _confirm(item, Catalog.website(item))


func _confirm(item: Dictionary, website: String) -> void:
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
    var open_settings: bool = current and (installed.enabled or not _repository.is_empty())
    if current:
        title = installed.name if open_settings else L10n.text("Enable %s?") % installed.name
        action = L10n.text("Open settings") if open_settings else L10n.text("Enable")
        access = installed.permissions
        if bundled: detail += "\n" + L10n.text("Included in this game · v%s") % installed.version
        elif _repository: detail += "\n" + L10n.text("This version is already installed.")
    elif not problem:
        if installed:
            title = L10n.text("Replace %s?") % installed.name
            if _repository:
                detail = "%s · %s · v%s\n%s · %s" % [L10n.text("Installed"), installed.name, installed.version, item.name, detail]
            action = L10n.text("Replace")
        if _repository:
            detail += "\n" + L10n.text("Only install plugins from publishers you trust. This plugin will start disabled.")
        else:
            detail += "\n" + L10n.text("Download from %s. Review the installed plugin before enabling it.") % Links.host(item.download_url)
    if access: detail += "\n" + L10n.text("Access · ") + ", ".join(access)
    if problem: detail += "\n" + problem
    _decision = U.col(_box, 0)
    var actions := Layout.confirmation(_decision, title, detail, "PluginInstall")
    var cancel := U.cancel(actions, L10n.text("Cancel"), _app.back)
    cancel.name = "CancelPluginInstall"
    _web_link(actions, website)
    if not problem:
        var button := U.primary(actions, action, Callable(), "right" if current else "download")
        button.name = "ConfirmPluginInstall"
        if open_settings:
            button.pressed.connect(_settings.bind(installed.id, installed.name))
        elif current:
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
    if _sample.is_valid():
        _downloaded.call_deferred(RESULT_SUCCESS, 200, PackedStringArray(), _sample.call(item.download_url), item, previous)
        return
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
    var prepared: Dictionary = _app.plugins.prepare_download(bytes, item, previous, _reviewed)
    if prepared.has("companion"):
        _review_companion(prepared)
        return
    var error: String = _app.plugins.install_prepared(prepared)
    if error: _error(error)
    else: _settings(item.manifest_id, item.name)


func _review_companion(prepared: Dictionary) -> void:
    _status.hide()
    _cancel_loading.hide()
    if _decision:
        _decision.hide()
        _decision.queue_free()
    _decision = U.col(_box, 0)
    var manifest: Dictionary = prepared.manifest
    var companion: Dictionary = prepared.companion
    var title := L10n.text("Install %s and its companion?") % manifest.name
    if prepared.previous: title = L10n.text("Replace %s and install its companion?") % manifest.name
    var detail := "v%s · %s" % [manifest.version, manifest.description]
    var problem: String = companion.get("error", "")
    if problem:
        detail += "\n" + problem
    else:
        detail += "\n" + (L10n.text("Managed companion · %s · %s") % [companion.name, companion.platform])
        detail += "\n" + L10n.text("Nooken starts this program under your account when you enable the plugin.")
    var access := Package.access(manifest)
    if access: detail += "\n" + L10n.text("Access · ") + ", ".join(access)
    if not manifest.setup.ubuntu_packages.is_empty():
        detail += "\n" + (L10n.text("Ubuntu archive packages · %s") % ", ".join(manifest.setup.ubuntu_packages))
        detail += "\n" + L10n.text("Review Ubuntu packages separately in plugin settings.")
    var actions := Layout.confirmation(_decision, title, detail, "CompanionInstall")
    var cancel := U.cancel(actions, L10n.text("Cancel"), _app.back)
    cancel.name = "CancelCompanionInstall"
    if not problem:
        var install := U.primary(actions, L10n.text("Install plugin and companion"), Callable(), "download")
        install.name = "ConfirmCompanionInstall"
        install.set_meta(&"agent_private", true)
        install.pressed.connect(_install_companion.bind(prepared, install))
    cancel.grab_focus()


func _install_companion(prepared: Dictionary, button: Button) -> void:
    button.disabled = true
    _status.text = L10n.text("Preparing the managed companion…")
    U.font_color(_status, U.SOFT)
    _status.show()
    _provisioning = prepared.manifest.id
    _app.plugins.install_with_companion(prepared, _companion_installed.bind(prepared.manifest, weakref(button)))


func _companion_installed(error: String, manifest: Dictionary, retry_button: WeakRef) -> void:
    _provisioning = ""
    if not _active(): return
    if error:
        _error(error, false)
        var button := retry_button.get_ref() as Button
        if button:
            button.disabled = false
            button.text = L10n.text("Retry")
        return
    _settings(manifest.id, manifest.name)


func _review_left(_previous: String, _next: String) -> void:
    _cancel_provisioning()


func _exit_tree() -> void:
    _cancel_provisioning()


func _cancel_provisioning() -> void:
    if _provisioning and is_instance_valid(_app) and is_instance_valid(_app.plugins):
        _app.plugins.cancel_companion_install(_provisioning)
        _provisioning = ""


func _download_failed() -> void:
    _error(L10n.text("Couldn’t download the plugin. Check your connection and try again."))


func _unavailable() -> void:
    if _repository: _error(L10n.text("Couldn’t read plugin.json from GitHub. Check your connection and try again."))
    else: _error(L10n.text("Couldn’t load the plugin catalog. Check your connection and try again."))


func _error(message: String, can_retry := true) -> void:
    _status.text = message
    _status.show()
    U.font_color(_status, &"settings.warning_text")
    if not can_retry: return
    var retry := U.secondary(Layout.flow(_box), L10n.text("Retry"), _app.open.bind(_app.mode, _app.args, false), "reload")
    retry.name = "RetryCatalog"
