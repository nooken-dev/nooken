extends SceneTree
## Add -- --live-catalog to exercise the public catalog and ZIP in a disposable profile.
const Game := preload("res://runtime/island.gd")
const Catalog := preload("res://plugins/host/catalog.gd")
const Requests := preload("res://plugins/host/install_requests.gd")
const Sample := preload("res://qa/fixtures/plugin_catalog.gd")
const Packages := preload("res://qa/fixtures/plugin_packages.gd")
var app
var failures := 0
var opened := ""
var live := "--live-catalog" in OS.get_cmdline_user_args()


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
            Catalog.SITE + "milewski/bad%2Fpath", Catalog.SITE + "milewski/too/many"]:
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
    if not live: app.modules.options.plugin_settings.sample_catalog = Sample.get_page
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
    _check(app.plugins.catalog_plugin(Sample.SNAPMAKER).is_empty(), "The community listing has no bundled copy")
    app.open("settings", {"category": "integrations"})
    _press("OpenPlugins")
    await _capture("plugins")
    _press("BrowsePlugins")
    var row := "Catalog_" + Sample.SLUG.validate_node_name()
    if not await _wait_for(row):
        _finish()
        return
    await _capture("catalog")
    var search := _find("DirectorySearch") as LineEdit
    search.text = "snapmaker"
    search.text_changed.emit(search.text)
    _check(_find(row).visible and not _find("Catalog_office").visible, "Search filters published plugins")
    await _capture("search")
    search.text_submitted.emit(search.text)
    if not await _wait_for("CancelPluginInstall"):
        _finish()
        return
    _check(_find("ConfirmPluginInstall") == null, "A source-only community listing cannot enable or install a bundled plugin")
    if not live:
        _check(_find("PluginInstallDetail").text.contains("hasn’t provided an installable ZIP"),
            "Explain why the listing currently opens the publisher website")
    await _capture("review")
    var nested: bool = app.feeds.nested
    app.feeds.nested = false
    _press("PluginWebsite")
    app.feeds.nested = nested
    _check(opened == url, "Open the exact Snapmaker listing")
    _press("CancelPluginInstall")
    _check(app.mode == "plugin_catalog" and _find("DirectorySearch").text == "snapmaker", "Cancel restores search")
    _check(app.plugins.catalog_plugin(Sample.SNAPMAKER).is_empty(), "Cancel leaves the community plugin uninstalled")
    search = _find("DirectorySearch")
    search.text_changed.emit(Catalog.COMMAND)
    search.text_changed.emit(Catalog.COMMAND + "m")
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
    _check(not app.plugins.install_download(bytes, Sample.SNAPMAKER, "").is_empty() and not app.plugins.installed_package_digest(Packages.PAINT),
        "Reject ZIP identity mismatches without installing")
    if live:
        app.close_all()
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


func _finish() -> void:
    await app.shutdown()
    print("Catalog issues ", failures)
    quit(1 if failures else 0)
