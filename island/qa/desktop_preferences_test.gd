extends "res://qa/ui_test.gd"
## Exercise the desktop and plugin routes through viewport input. Hosted
## desktops expose a live dock. Other hosts edit the same stock sections.
const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")


# Keep connection changes in memory on every platform. The CLI fixture has
# its own integration suite in tailscale_test.gd.
class FixtureClient extends "res://plugins/tailscale/client.gd":
    func refresh(_settings := false) -> void:
        state = "Running"
        preferences = {"accept-dns":true, "accept-routes":true, "hostname":"QA", "exit-node":""}
        changed.emit()

    func set_preference(key: String, value: Variant) -> void:
        preferences = preferences.duplicate()
        preferences[key] = value
        changed.emit()

    func toggle() -> void:
        state = "Stopped" if state == "Running" else "Running"
        changed.emit()


func _control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func _press(id: String) -> bool:
    var control := _control(id) as BaseButton
    if not control or not control.is_visible_in_tree() or control.disabled:
        check(false, "Missing or inactive " + id + " in " + game.mode)
        return false
    var target: Control = control
    var parent := control.get_parent()
    while parent:
        if parent is ScrollContainer:
            parent.ensure_control_visible(target)
            target = parent
            await process_frame
        parent = parent.get_parent()
    await click(control)
    await process_frame
    await process_frame
    return true


func _desktop() -> void:
    game.open("settings", {"category":"desktop"})
    await create_timer(.28).timeout
    if not await _press("OpenWindowSettings"): return
    if game.feeds.nested:
        var space = game.monitors.workspace
        if not await _press("DefaultNiri"): return
        check(space.default_layout() == "niri", "Set the scrolling layout")
        check(_control("WindowPreview").get("mode")=="niri","Preview uses the selected layout")
        if not await _press("DefaultTiled"): return
        check(space.default_layout() == "tiled", "Select another default")
        if not await _press("OpenWindowAppearance"): return
    check(game.mode == "stock_settings" and "desktop.windows" in game.args.get("sections", [])
        and _control("StockSearch") != null, "Window appearance opens its stock fields")
    var sample = _control("WindowPreview")
    var bounds := _control("WindowExample").get_global_rect()
    check(game.ui.overlay.get_global_rect().encloses(bounds),"Window preview fits inside the viewport")
    var editor = _control("StockScroll").get_parent()
    var row = editor._visible_rows["desktop.windows.border_width_px"]
    var slider = row.find_children("*","HSlider",true,false)[0]
    var original: float = slider.value
    slider.value = 8 if original!=8 else 4
    check(sample.style.border_width_px==slider.value and not _control("StockApply").disabled,
        "Staged border width updates the preview before Apply")
    slider.value = original
    var shadow = editor._visible_rows["desktop.windows.shadow_opacity"]
    var opacity = shadow.find_children("*","HSlider",true,false)[0]
    var saved_opacity: float = opacity.value
    opacity.value = .68
    check(is_equal_approx(sample.style.shadow_opacity,.68),"Preview opacity as a fraction of full shadow")
    opacity.value = saved_opacity
    if not await _press("MenuBack"): return
    if game.feeds.nested and not await _press("DoneWindowSettings"): return
    check(game.mode == "settings" and game.args.category == "desktop", "Window settings return to Desktop & HUD")
    if not await _press("OpenDockSettings"): return
    if game.feeds.nested:
        var dock = game.monitors.workspace.dock
        if not await _press("dock_position1"): return
        check(dock.edge == "bottom", "Move the live dock to the bottom")
        if not await _press("dock_visibility1"): return
        check(dock.visibility_mode == "overlay", "Select overlay mode")
        if not await _press("dock_visibility2"): return
        check(dock.visibility_mode == "auto_hide", "Select auto-hide")
        if not await _press("dock_position0"): return
        check(dock.edge == "top", "Move the live dock to the top")
        var before: int = dock.items.count("divider")
        if not await _press("AddDockDivider"): return
        check(dock.items.count("divider") == before + 1, "Add a divider to the dock")
        if not await _press("ResetDockItems"): return
        check(dock.items.count("divider") == before, "Restore the dock")
        if not await _press("DoneDockSettings"): return
    else:
        check(game.mode == "stock_settings" and game.args.get("sections") == ["desktop.dock"]
            and _control("StockSearch") != null, "Edit dock defaults on a host without live desktop windows")
        if not await _press("MenuBack"): return
    check(game.mode == "settings" and game.args.category == "desktop", "Dock settings return to Desktop & HUD")
    if not await _press("OpenHudAnimation"): return
    if not await _press("HudMotionStyle1"): return
    check(_control("HudMotion_stagger_ms").editable, "Center first enables stagger")
    if not await _press("HudMotionPreview"): return
    var demo: Tween = game.modules.options.hud_animation._demo
    check(demo and demo.is_running(), "Preview animates inside the menu")
    if not await _press("HudMotionDefaults"): return
    check(Motion.preferences(game.db.settings.hud_animation) == Motion.DEFAULTS, "Reset the motion settings")
    if not await _press("HudMotionDone"): return
    check(game.mode == "settings" and game.args.category == "desktop", "HUD animation returns to Desktop & HUD")


func _plugins() -> void:
    game.open("settings", {"category":"integrations"})
    await create_timer(.28).timeout
    if not await _press("OpenPlugins"): return
    var frame := _control("OptionsPage")
    if not frame:
        check(false, "Plugins have a menu frame")
        return
    var menu_size := frame.size
    for entry in game.plugins.list_plugins():
        if not await _press("Plugin_" + entry.id.validate_node_name()): return
        check(game.mode == "plugin_details" and game.args.get("plugin") == entry.id
            and _control("OptionsPage").size == menu_size, "Open " + entry.name + " in the same menu frame")
        if entry.id == "puffin.tailscale":
            if not await _press("TailscalePref_accept-dns"): return
            check(not game.plugins.plugin(entry.id).client.preferences["accept-dns"],
                "The embedded network control updates only the fixture")
        if not await _press("MenuBack"): return
        check(game.mode == "plugins", "Back returns to the installed plugin directory")


func exercise() -> void:
    var folder := profile_root().path_join("desktop-preferences-%d-%d" % [Time.get_ticks_usec(), randi()])
    DirAccess.make_dir_recursive_absolute(folder)
    var config := folder.path_join("qa.toml")
    var file := FileAccess.open(config, FileAccess.WRITE)
    file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n")
    file.close()
    OS.set_environment("PUFFIN_GAME_CONFIG", config)
    root.size = Vector2i(1920, 1080)
    await boot(folder.path_join("island"))
    game.force_input = true
    var network = game.plugins.plugin("puffin.tailscale")
    var previous = network.client
    network.client = FixtureClient.new()
    network.add_child(network.client)
    # Target the canvas directly. A minimum OS window size can mask compact layouts.
    for canvas in [Vector2(1920, 1080), Vector2(1366, 768), Vector2(580, 510)]:
        U.apply_theme("dark" if canvas.x == 1366 else "light")
        game.ui.overlay.size = canvas
        print("Desktop preferences at ", canvas)
        await _desktop()
        game.close_all()
        await _plugins()
        game.close_all()
    network.client = previous
    await done()
