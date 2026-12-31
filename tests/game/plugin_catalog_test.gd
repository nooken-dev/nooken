extends SceneTree
## Add -- --live-catalog or -- --live-github to exercise real downloads in a disposable profile.
const Game := preload("res://runtime/island.gd")
const Catalog := preload("res://plugins/host/catalog.gd")
const Requests := preload("res://plugins/host/install_requests.gd")
const Sample := preload("res://qa/fixtures/plugin_catalog.gd")
const Packages := preload("res://qa/fixtures/plugin_packages.gd")
var app
var failures := 0
var opened := ""
var live := "--live-catalog" in OS.get_cmdline_user_args()
var live_github := "--live-github" in OS.get_cmdline_user_args()
var repository_manifest := Sample.GITHUB.duplicate(true)
var release_zip := PackedByteArray()
var downloads := 0


func _initialize() -> void:
    _run.call_deferred()


func _check(ok: bool, label: String) -> void:
    if not ok: failures += 1
    print("PASS " if ok else "FAIL ", label)


func _find(target: String) -> Control:
    return app.ui.overlay.find_child(target, true, false)


func _press(target: String) -> void:
    var button := _find(target) as Button
    _check(button != null and not button.disabled, target)
    if button and not button.disabled: button.pressed.emit()


func _wait_for(target: String) -> bool:
    var end := Time.get_ticks_msec() + 20000
    while not _find(target) and not _find("RetryCatalog") and Time.get_ticks_msec() < end:
        await process_frame
    var found := _find(target) != null
    _check(found, "Show " + target)
    if not found and _find("CatalogStatus"): print(_find("CatalogStatus").text)
    return found


func _capture(name: String) -> void:
    var folder := OS.get_environment("NOOKEN_CATALOG_CAPTURE")
    if not folder: return
    await create_timer(0.65).timeout
    await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(folder.path_join(name + ".png"))
    await create_timer(1.0).timeout


func _run() -> void:
    var command := "nooken plugin install " + Sample.SLUG
    var uri := "nooken://install/" + Sample.SLUG
    var url := Catalog.SITE + Sample.COMMUNITY_PATH
    for value: String in [command, uri]:
        _check(Catalog.parse(value) == Sample.SLUG, value)
    for value: String in [url, url + "/", url + "?lang=pt#install"]:
        _check(Catalog.parse(value) == Sample.COMMUNITY_PATH, value)
    _check(Catalog.detail_url(Sample.COMMUNITY_PATH) == Catalog.COMMUNITY_API + "/" + Sample.COMMUNITY_PATH,
        "Resolve community links through the publisher-scoped API")
    for bad: String in ["office", command + "; echo bad", command + "\nother", uri + "?now", uri + "/file",
            "https://plugins.nooken.dev.invalid/plugin/?slug=office", "nooken://install/../file", "nooken://install/" + "x".repeat(201),
            Catalog.SITE + "example/bad%2Fpath", Catalog.SITE + "example/too/many"]:
        _check(not Catalog.parse(bad), "Ignore invalid request")
    _check(Catalog.parse(Catalog.SITE + "zh/office/") == "office", "Localized built-in URL")
    var folder := ProjectSettings.globalize_path("user://catalog-qa-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(folder)
    var config := folder.path_join("qa.toml")
    var file := FileAccess.open(config, FileAccess.WRITE)
    file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n")
    file.close()
    OS.set_environment("NOOKEN_GAME_CONFIG", config)
    app = Game.new()
    app.qa_path = folder.path_join("Island")
    root.add_child(app)
    await app.started
    if live_github:
        var target := OS.get_environment("NOOKEN_TEST_GITHUB_URL")
        if Catalog.github_repository(target):
            await _github(target)
        else:
            _check(false, "Set NOOKEN_TEST_GITHUB_URL to a trusted public plugin repository")
        _finish()
        return
    app.modules.options.plugin_settings.sample_catalog = Sample.get_page
    app.shell_open_browser = func(link): opened = link; return OK
    var requests := Requests.new()
    app.add_child(requests)
    requests.start_listening(app)
    requests.stop()
    var official := {"slug": "christmas", "manifest_id": "nooken.christmas", "type": "source",
        "source_url": "https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/christmas"}
    _check(app.plugins.catalog_plugin(official).get("id") == "nooken.christmas", "The official repository identifies the build-time extension")
    var spoof := official.duplicate()
    spoof.source_url = "https://github.com/example/unrelated"
    _check(app.plugins.catalog_plugin(spoof).is_empty(), "Unrelated repository cannot enable a built-in")
    _check(not Catalog.problem(spoof, {}).is_empty(), "No arbitrary source execution")
    _check(app.plugins.catalog_plugin(Sample.COMMUNITY).is_empty(), "The community listing has no bundled copy")
    app.open("settings", {"category": "integrations"})
    _press("OpenPlugins")
    await _capture("plugins")
    _press("BrowsePlugins")
    var row := "Catalog_" + Sample.SLUG.validate_node_name()
    if not await _wait_for(row):
        _finish()
        return
    await process_frame
    for entry: String in [row, "Catalog_office"]:
        var icon := _find(entry).get_node("Line").get_child(0) as TextureRect
        _check(icon.texture != null and icon.texture != app.ui.badge("group"),
            "Render the published thumbnail for " + entry)
    await _capture("catalog")
    var search := _find("DirectorySearch") as LineEdit
    search.text = "harbor"
    search.text_changed.emit(search.text)
    _check(_find(row).visible and not _find("Catalog_office").visible, "Search filters published plugins")
    await _capture("search")
    search.text_submitted.emit(search.text)
    if not await _wait_for("CancelPluginInstall"):
        _finish()
        return
    _check(_find("ConfirmPluginInstall") == null, "A source-only community listing cannot enable or install a bundled plugin")
    _check(_find("PluginInstallDetail").text.contains("hasn’t provided an installable ZIP"),
        "Explain why the listing currently opens the publisher website")
    await _capture("review")
    var nested: bool = app.feeds.nested
    app.feeds.nested = false
    _press("PluginWebsite")
    app.feeds.nested = nested
    _check(opened == url, "Open the publisher-scoped community listing")
    _press("CancelPluginInstall")
    _check(app.mode == "plugin_catalog" and _find("DirectorySearch").text == "harbor", "Cancel restores search")
    _check(app.plugins.catalog_plugin(Sample.COMMUNITY).is_empty(), "Cancel leaves the community plugin uninstalled")
    search = _find("DirectorySearch")
    search.text_changed.emit(Catalog.COMMAND)
    search.text_changed.emit(Catalog.COMMAND + "h")
    _check(app.mode == "plugin_catalog", "Typing a partial slug keeps the search open")
    search.text_submitted.emit(command)
    _check(app.mode == "plugin_install" and app.args.slug == Sample.SLUG, "Enter reviews a typed command")
    app.back()
    app.close_all()
    if "--desktop-requests" in OS.get_cmdline_user_args():
        print("Waiting for clipboard")
        requests.start()
        await _wait_for("CancelPluginInstall")
        requests.stop()
    else:
        requests._copied(Catalog.parse(command))
    requests._poll()
    _check(app.mode == "plugin_install", "A copied install command opens review")
    if not await _wait_for("CancelPluginInstall"):
        _finish()
        return
    _press("CancelPluginInstall")
    requests._copied(Catalog.parse(command))
    requests._poll()
    _check(not app.mode, "Do not re-prompt on an unchanged clipboard")
    if "--desktop-requests" in OS.get_cmdline_user_args():
        print("Waiting for command")
        requests.start()
        if not await _wait_for("CancelPluginInstall"):
            _finish()
            return
        requests.stop()
        _check(app.args.slug == Sample.SLUG, "The terminal command reaches the running player")
        _press("CancelPluginInstall")
        print("Waiting for link")
        requests.start()
        await _wait_for("CancelPluginInstall")
        requests.stop()
    else:
        requests.receive(uri)
    requests._poll()
    if not await _wait_for("CancelPluginInstall"):
        _finish()
        return
    _check(_find("ConfirmPluginInstall") == null and _find("PluginWebsite") != null,
        "The install link offers the same publisher page without enabling a plugin")
    var bytes := FileAccess.get_file_as_bytes(Packages.PAINT_ZIP)
    _check(not app.plugins.install_download(bytes, Sample.COMMUNITY, "").is_empty() and not app.plugins.installed_package_digest(Packages.PAINT),
        "Reject ZIP identity mismatches without installing")
    if not live: await _github(Sample.REPOSITORY)
    if live:
        app.close_all()
        app.modules.options.plugin_settings.sample_catalog = Callable()
        app.open("plugin_catalog")
        var paste := _find("DirectorySearch") as LineEdit
        paste.text_changed.emit("nooken plugin install hermes")
        if await _wait_for("ConfirmPluginInstall"):
            await _capture("zip")
            _press("ConfirmPluginInstall")
            await _wait_for("TogglePlugin")
            _check(app.plugins.installed_package_digest("nooken.hermes") != "" and not _find("TogglePlugin").button_pressed,
                "Install live Hermes ZIP with activation pending")
            await _capture("installed")
    _finish()


func _sample_response(url: String) -> Variant:
    if url == Sample.MANIFEST_URL: return JSON.parse_string(JSON.stringify(repository_manifest))
    if url == Sample.GITHUB.package_url:
        downloads += 1
        return release_zip
    return Sample.get_page(url)


func _archive(manifest: Dictionary) -> PackedByteArray:
    var path: String = app.qa_path.path_join("release.zip")
    var zip := ZIPPacker.new()
    if zip.open(path) != OK: return PackedByteArray()
    zip.start_file("plugin.json")
    zip.write_file(JSON.stringify(manifest).to_utf8_buffer())
    zip.close_file()
    zip.start_file(manifest.wasm)
    zip.write_file(FileAccess.get_file_as_bytes("res://qa/fixtures/plugin_qa.wasm"))
    zip.close_file()
    zip.close()
    return FileAccess.get_file_as_bytes(path)


func _paste(value: String) -> void:
    var search := _find("DirectorySearch") as LineEdit
    search.grab_focus()
    search.text = value
    search.caret_column = value.length()
    search.text_changed.emit(value)


func _github(repository: String) -> void:
    app.close_all()
    var path := Catalog.github_repository(repository)
    var id: String = path.replace("/", ".") if live_github else Sample.GITHUB.id
    if not live_github: app.modules.options.plugin_settings.sample_catalog = _sample_response
    _check(Catalog.parse(repository).is_empty(), "Copying a repository alone never triggers clipboard review")
    app.open("settings", {"category": "integrations"})
    _press("OpenPlugins")
    await _capture("github-plugins")
    _paste(repository)
    _check(app.mode == "plugin_install", "Pasting a GitHub URL in Plugins opens review")
    if app.mode != "plugin_install" or not await _wait_for("ConfirmPluginInstall"): return
    var detail: String = _find("PluginInstallDetail").text
    _check(detail.contains(path), "Review identifies the repository")
    if not live_github:
        _check(detail.contains("127.0.0.1:49152/progress") and detail.contains("127.0.0.1:49152/gallery"),
            "Review identifies both local endpoints")
    _check(_find("CancelPluginInstall").has_focus(), "GitHub review starts on Cancel")
    await _capture("github-review")
    _press("CancelPluginInstall")
    _check(app.mode == "plugins" and downloads == 0 and not app.plugins.installed_package_digest(id),
        "Cancel returns to Plugins without fetching or installing a ZIP")
    if not live_github:
        _press("BrowsePlugins")
        for bad: String in ["https://github.com.invalid/owner/demo", "https://github.com/user/repo/tree/main",
                "https://github.com/user/..", "https://github.com/owner%2Frepo/name", "http://github.com/user/repo",
                Sample.REPOSITORY + "#readme\nother", "https://github.com@other.example/user/repo"]:
            _check(Catalog.github_repository(bad).is_empty(), "Ignore invalid GitHub repository " + bad.strip_escapes())
            _paste(bad)
            _check(_find("CatalogStatus").visible and not _find("ConfirmPluginInstall"), "Explain the invalid GitHub URL")
            if app.mode == "plugin_install": app.back()
        for patch: Dictionary in [{"api": 99}, {"min_game_version": "98.0.0"}, {"id": "someone.else"},
                {"permissions": ["unknown"]}, {"package_url": null},
                {"package_url": "https://github.com/other/repo/releases/download/v1/package.zip"},
                {"package_url": Sample.REPOSITORY + "/releases/download/../package.zip"}]:
            repository_manifest = Sample.GITHUB.merged(patch, true)
            _paste(Sample.REPOSITORY + ".git/")
            if not await _wait_for("RetryCatalog"): return
            _check(not _find("ConfirmPluginInstall") and not downloads, "Reject invalid repository metadata before download")
            app.back()
        repository_manifest = Sample.GITHUB.merged({"icon": "missing.png"})
        release_zip = _archive(repository_manifest)
        _paste(Sample.REPOSITORY)
        if not await _wait_for("ConfirmPluginInstall"): return
        _press("ConfirmPluginInstall")
        if not await _wait_for("RetryCatalog"): return
        _check(not app.plugins.installed_package_digest(id), "A matching manifest still requires all declared files in the ZIP")
        app.back()
        repository_manifest = Sample.GITHUB.duplicate(true)
        var interface := {
            "entry": "overview",
            "views": {"overview":{"title":"Overview","data":"/view"}, "image":{"title":"Image","image":"feed","refresh":0.5}},
            "images": {"feed":{"path":"/feed","alt":"Feed"}},
            "action": "/settings",
            "widget": {"title":"Sample widget","shortcut":"image","image":"feed"},
        }
        repository_manifest.min_game_version = "0.2.1-beta"
        repository_manifest.local_service.erase("page_path")
        for invalid: Dictionary in [{"entry": "missing"}, {"action": "http://other.example/settings"},
                {"action": "//other.example/settings"}, {"action": "/foo/../other"}, {"views": {}},
                {"widget": {"title":"Example", "image":"/undeclared"}},
                {"widget": {"title":"Example", "image":42}}]:
            repository_manifest.local_service.ui = interface.merged(invalid, true)
            _paste(Sample.REPOSITORY)
            if not await _wait_for("RetryCatalog"): return
            _check(not _find("ConfirmPluginInstall"), "Reject invalid local plugin views before approving access")
            app.back()
        repository_manifest.local_service.ui = interface
        _paste(Sample.REPOSITORY)
        if not await _wait_for("ConfirmPluginInstall"): return
        var changed := repository_manifest.duplicate(true)
        changed.local_service.ui.action = "/different-settings"
        release_zip = _archive(changed)
        _press("ConfirmPluginInstall")
        if not await _wait_for("RetryCatalog"): return
        _check(not app.plugins.installed_package_digest(id),
            "Reject a ZIP that changes a local write endpoint after approval")
        app.back()
        release_zip = _archive(repository_manifest)
        _paste(Sample.REPOSITORY)
        if not await _wait_for("ConfirmPluginInstall"): return
        _press("ConfirmPluginInstall")
        _press("CancelPluginInstall")
        await process_frame
        _check(app.mode == "plugin_catalog" and not app.plugins.installed_package_digest(id),
            "Leaving review ignores a pending ZIP response")
        _paste("old search ".repeat(8))
    _paste(repository)
    _check(app.mode == "plugin_install", "Pasting over an existing filter still opens review")
    if app.mode != "plugin_install": return
    if not await _wait_for("ConfirmPluginInstall"): return
    await _capture("github-confirm")
    _press("ConfirmPluginInstall")
    if not await _wait_for("TogglePlugin"): return
    _check(app.args.plugin == id and not _find("TogglePlugin").button_pressed and app.plugins.installed_package_digest(id) != "",
        "Install the reviewed GitHub release with activation pending")
    await _capture("github-installed")
    _press("TogglePlugin")
    await process_frame
    _check(app.plugins.catalog_plugin({"manifest_id": id, "type": "external"}).get("active", false),
        "The player can enable the installed ZIP separately")
    await _capture("github-enabled")
    if not live_github: await _replacement(id)


func _replacement(id: String) -> void:
    var original: String = app.plugins.installed_package_digest(id)
    var before := downloads
    app.back()
    _paste(Sample.REPOSITORY + "/?tab=readme")
    if not await _wait_for("ConfirmPluginInstall"): return
    _press("ConfirmPluginInstall")
    _check(app.mode == "plugin_details" and downloads == before, "The same version opens settings without another download")
    app.back()
    repository_manifest.version = "1.2.0"
    var search := _find("DirectorySearch") as LineEdit
    for letter in Sample.REPOSITORY:
        search.insert_text_at_caret(letter)
        search.text_changed.emit(search.text)
    _check(app.mode == "plugin_catalog", "Typing a repository waits for Enter")
    search.text_submitted.emit(search.text)
    if not await _wait_for("ConfirmPluginInstall"): return
    var review: String = _find("PluginInstallTitle").text + _find("PluginInstallDetail").text
    _check(review.contains("1.1.0") and review.contains("1.2.0"), "Replacement identifies the installed and proposed versions")
    _press("ConfirmPluginInstall")
    if not await _wait_for("RetryCatalog"): return
    _check(app.plugins.installed_package_digest(id) == original and app.plugins.catalog_plugin(Sample.COMMUNITY).active,
        "A release with stale metadata leaves the active version and approval intact")
    release_zip = _archive(repository_manifest)
    _press("RetryCatalog")
    if not await _wait_for("ConfirmPluginInstall"): return
    _press("ConfirmPluginInstall")
    if not await _wait_for("TogglePlugin"): return
    _check(app.plugins.installed_package_digest(id) != original and not _find("TogglePlugin").button_pressed,
        "A confirmed replacement starts disabled")


func _finish() -> void:
    await app.shutdown()
    print("Catalog issues ", failures)
    quit(1 if failures else 0)
