extends "res://qa/ui_test.gd"
## Exercise version checks through Settings, the agent installer and profile reopen.

const Package := preload("res://plugins/host/package.gd")
const Release := preload("res://runtime/release_version.gd")
const Authoring := preload("res://desktop/agent_authoring.gd")
const PROJECT_VERSION := "application/config/version"
const ID := "example.version-test"
const BLOCKED_ID := "example.unsupported-api-test"
const INCOMING := "version-test.zip"


func exercise() -> void:
    var base := Release.current()
    var parts := Release.components(base)
    check(parts.size() == 3, "The project declares a valid base release")
    check(Package.API == 1, "The Plugin API starts at 1")
    if parts.is_empty():
        quit(1)
        return
    var future := "%d.%d.0" % [parts[0], parts[1] + 1]
    _version_order(base)
    await boot()
    game.force_input = true
    var profile: String = db.root
    var plugins = game.plugins
    var path: String = plugins.plugin_uploads_directory().path_join(INCOMING)
    var incompatible: String = plugins.plugins_directory().path_join("plugin-" + BLOCKED_ID + ".zip")
    var installed: String = plugins.plugins_directory().path_join("plugin-" + ID + ".zip")

    game.open("settings", {"category": "system"})
    var version := _control("GameVersion") as Label
    check(version != null and base in version.text, "System Settings shows the release version")
    check(plugins.list_plugins().all(func(entry): return not Release.components(entry.min_game_version).is_empty()),
        "Every included plugin declares its minimum game version")
    var authoring := Authoring.call_tool(game, "nooken_authoring", {})
    check(authoring.get("game_version") == base and authoring.plugins.get("api") == Package.API
        and "min_game_version" in authoring.plugins.required_fields,
        "MCP authoring advertises the Plugin API, the base release, and the required manifest field")

    game.open("plugins")
    for requirement in [null, 1.1, "1.1", "01.1.0", "1.1.0-rc.1", "1.1.0\n"]:
        check(_zip(path, ID, "1.0.0", requirement), "Stage a package with requirement %s" % str(requirement))
        check("min_game_version" in plugins.install_package(path) and not FileAccess.file_exists(installed),
            "Reject a missing or malformed minimum before writing a package")
    for api in [Package.API + 1, true, "1"]:
        check(_zip(path, ID, "1.0.0", base, api), "Stage a ZIP with an unsupported API")
        check("Nooken plugin API" in plugins.install_package(path) and not FileAccess.file_exists(installed),
            "Reject the unsupported API before writing a package")
    for permission in ["local_network", "printer_status"]:
        check(_zip(path, ID, "1.0.0", base, Package.API, [permission]), "Stage a ZIP declaring local network access")
        check("unsupported event or permission" in plugins.install_package(path) and not FileAccess.file_exists(installed),
            "ZIP packages cannot declare a source extension permission")
    var legacy := {"id": ID, "name": "Legacy ZIP", "version": "1.0.0", "api": Package.API,
        "min_game_version": base, "wasm": "guest.wasm",
        "permissions": ["walking_path", "theme_overrides", "host_theme", "sound_effects", "hud", "notifications", "system_metrics"]}
    var normalized := Package._manifest(legacy, {}, false)
    check(not normalized.has("error") and normalized.permissions == ["system_metrics"],
        "Legacy names load without adding permissions or discarding sensitive access")
    check(_zip(path, ID, "1.0.0", future), "Stage an add-on that needs a newer game")
    game.modules.options.plugin_settings._install(path)
    var feedback := _control("PluginFeedback") as Label
    check(feedback != null and feedback.is_visible_in_tree() and future in feedback.text and base in feedback.text
        and not FileAccess.file_exists(installed), "The ZIP installer explains both versions and leaves the profile untouched")

    check(_zip(path, ID, "1.0.0", base, Package.API, ["notifications", "hud"]),
        "Stage a legacy package whose minimum matches the base")
    var inspection: Dictionary = plugins.agent_install_package(INCOMING, "", "", false)
    check(inspection.get("min_game_version") == base and inspection.has("digest"), "The agent can inspect a compatible ZIP")
    if not inspection.has("digest"):
        await done()
        return
    check(inspection.get("permissions") == [] and not inspection.requires_review,
        "Legacy presentation permissions do not trigger review on agent installation")
    var first: Dictionary = plugins.agent_install_package(INCOMING, inspection.digest, "", true)
    check(first.get("active", false), "The agent installs and enables at the exact minimum release")
    var first_digest := FileAccess.get_sha256(installed)
    check(_zip(path, ID, "1.1.0", future), "Stage an incompatible replacement")
    var rejected: Dictionary = plugins.agent_install_package(INCOMING, "", "", false)
    check(future in rejected.get("error", "") and not rejected.has("digest"), "Agent inspection refuses a newer minimum")
    check(future in plugins.install_package(path) and _entry(ID).active and FileAccess.get_sha256(installed) == first_digest,
        "An incompatible replacement preserves the installed bytes and active plugin")

    await _reopen(profile, future)
    plugins = game.plugins
    inspection = plugins.agent_install_package(INCOMING, "", "", false)
    check(inspection.get("min_game_version") == future and inspection.get("installed_digest") == first_digest,
        "The same replacement becomes compatible after the game upgrades")
    if not inspection.has("digest"):
        ProjectSettings.set_setting(PROJECT_VERSION, base)
        await done()
        return
    var updated: Dictionary = plugins.agent_install_package(INCOMING, inspection.digest, first_digest, true)
    check(updated.get("active", false) and _entry(ID).version == "1.1.0", "Enable the replacement on the newer release")
    var approval: String = FileAccess.get_sha256(installed)
    check(_zip(incompatible, BLOCKED_ID, "1.0.0", base, Package.API + 1), "Seed an incompatible ZIP in the disposable profile")
    db.settings.get_or_add("plugins", {})[BLOCKED_ID] = FileAccess.get_sha256(incompatible)
    check(db.persist("settings", db.settings), "Record an approval for the incompatible package")

    await _reopen(profile, base)
    plugins = game.plugins
    var blocked := _entry(ID)
    check(blocked.get("blocked", false) and not blocked.active and not blocked.enabled
        and blocked.version == "1.1.0" and blocked.min_game_version == future, "A rollback lists the installed version and disables the plugin")
    check(FileAccess.get_sha256(installed) == approval and db.settings.plugins.get(ID) == approval,
        "Rollback keeps the ZIP and its saved approval")
    check(future in plugins.set_enabled(ID, true), "Manually enabling cannot bypass the compatibility check")
    game.open("plugin_details", {"plugin": ID, "title": "Version test settings"})
    var toggle := _control("TogglePlugin") as Button
    var minimum := _control("PluginMinimumVersion") as Label
    check(toggle != null and toggle.disabled and minimum != null and future in minimum.text,
        "Settings shows the minimum release and disables the toggle")

    var unsupported := _entry(BLOCKED_ID)
    check(unsupported.get("blocked", false) and not unsupported.active and unsupported.version == "1.0.0",
        "A ZIP with an unsupported API stays visible and inactive")
    check(_zip(path, BLOCKED_ID, "1.0.1", base), "Stage a replacement ZIP with the supported API")
    inspection = plugins.agent_install_package(INCOMING, "", "", false)
    if inspection.has_all(["digest", "installed_digest"]):
        var migrated: Dictionary = plugins.agent_install_package(INCOMING, inspection.digest, inspection.installed_digest, true)
        check(migrated.get("active", false), "Replace the blocked package through the regular installer")
    else:
        check(false, "Inspect an updated ZIP for the blocked package")

    await _reopen(profile, future)
    check(_entry(ID).active and FileAccess.get_sha256(installed) == approval,
        "Returning to a compatible base restores the previously approved bytes")
    ProjectSettings.set_setting(PROJECT_VERSION, base)
    await done()


func _version_order(base: String) -> void:
    ProjectSettings.set_setting(PROJECT_VERSION, "1.10.2")
    check(Release.minimum_error("1.9.99").is_empty(), "Compare the minor version numerically")
    check(Release.minimum_error("1.10.1").is_empty(), "Accept an older patch")
    check(not Release.minimum_error("1.10.11").is_empty(), "Compare the patch version numerically")
    check(not Release.minimum_error("2.0.0").is_empty(), "Reject a newer major version")
    ProjectSettings.set_setting(PROJECT_VERSION, base)


func _entry(id: String) -> Dictionary:
    for entry: Dictionary in game.plugins.list_plugins():
        if entry.id == id: return entry
    return {}


func _control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false) as Control


func _reopen(profile: String, version: String) -> void:
    await game.shutdown()
    db = null
    game.queue_free()
    await process_frame
    await process_frame
    ProjectSettings.set_setting(PROJECT_VERSION, version)
    await boot(profile)
    game.force_input = true


func _zip(path: String, id: String, version: String, minimum: Variant, api: Variant = Package.API, permissions := []) -> bool:
    var manifest := {"id": id, "name": "Version test", "api": api, "version": version, "permissions": permissions}
    if minimum != null: manifest.min_game_version = minimum
    var zip := ZIPPacker.new()
    if zip.open(path) != OK or zip.start_file("plugin.json") != OK: return false
    var saved := zip.write_file(JSON.stringify(manifest).to_utf8_buffer()) == OK
    zip.close_file()
    return zip.close() == OK and saved
