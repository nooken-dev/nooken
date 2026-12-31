extends "res://qa/ui_test.gd"
## The catalog response is offline. The player, ZIP reader, controls and travel are real.
const ID := "nooken.moon"
const ZIP := "https://github.com/nooken-dev/nooken-plugins/releases/download/moon-v1.2.0/moon.zip"
const LISTING := {
    "slug":"moon", "name":"Moon", "publisher":"Nooken", "manifest_id":ID, "version":"1.2.0",
    "description":"Fly to a tiny moon, furnish a lunar habitat and explore the far side.",
    "permissions":["Run verified first-party code with the same access as the game"],
    "download_url":ZIP, "source_url":"https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/moon",
    "type":"zip", "minimum_game_version":"0.2.3-beta",
}
var _bytes: PackedByteArray


func _response(url: String) -> Variant:
    if url == ZIP: return _bytes
    return {"data": LISTING} if url.ends_with("/moon") else {"data": [LISTING]}


func _press(name: String) -> bool:
    await create_timer(.8).timeout
    var button := game.ui.overlay.find_child(name, true, false) as BaseButton
    check(button != null and not button.disabled, name)
    if not button or button.disabled: return false
    await click(button)
    await create_timer(.35).timeout
    return true


func exercise() -> void:
    await boot()
    game.force_input = true
    _bytes = FileAccess.get_file_as_bytes(OS.get_environment("NOOKEN_QA_MOON_PACKAGE"))
    game.modules.options.plugin_settings.sample_catalog = _response
    game.open("plugins")
    for control in ["BrowsePlugins", "Catalog_moon", "ConfirmPluginInstall"]:
        if not await _press(control):
            await done()
            return
    var manager = game.plugins
    var entry: Dictionary = manager.catalog_plugin(LISTING)
    check(entry and not entry.bundled and not entry.enabled and not entry.active
        and manager.package_icon(ID) != null and not entry.permissions.is_empty(),
        "Review the installed icon, release and native access before enabling")
    if not entry:
        await done()
        return
    var path: String = manager.plugins_directory().path_join("plugin-" + ID + ".zip")
    var copy := FileAccess.open(path, FileAccess.WRITE)
    copy.store_buffer(_bytes)
    copy.store_8(1)
    copy.close()
    check(not manager.set_enabled(ID,true).is_empty() and not manager.plugin(ID)
        and not FileAccess.file_exists("res://plugins/native/moon/plugin.gd"),
        "A modified copy cannot mount, even after the original ZIP passed review")
    copy = FileAccess.open(path, FileAccess.WRITE)
    copy.store_buffer(_bytes)
    copy.close()
    if not await _press("TogglePlugin") or not manager.plugin(ID):
        check(false,"Enable the original package")
        await done()
        return
    check(manager.catalog_plugin(LISTING).active, "Activate the installed plugin")
    await create_timer(.7).timeout
    game.close_all()
    await create_timer(.45).timeout
    await keyboard(KEY_T)
    if await _press("TravelDestination_moon"):
        var until := Time.get_ticks_msec() + 30000
        while game.busy and Time.get_ticks_msec() < until: await process_frame
        check(db.area == "@moon" and db.objects.has("moon_jeep") and db.objects.has("moon_home"),
            "Travel to the furnished landing site after installation")
    await create_timer(1.5).timeout
    await done()
