extends "res://qa/ui_test.gd"
## Exercise the desktop and plugin routes through viewport input. Hosted
## desktops expose a live dock. Other hosts edit the same stock sections.
const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")
const Book := preload("res://ui/menu_book.gd")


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


func _direct_links() -> void:
    for sample in [
        [["desktop.dock"], "desktop"],
        [["desktop.layout", "desktop.windows"], "desktop"],
        [["desktop.windows", "desktop.layout"], "desktop"],
        [["input.shortcuts"], "controls"],
        [[], "system"],
    ]:
        var category: String = sample[1]
        var target := {"sections":sample[0]} if sample[0] else {}
        game.open("stock_settings",target,false)
        await process_frame
        await process_frame
        var picker := _control("SettingsCategory") as OptionButton
        check(picker.selected == Book.SETTINGS.keys().find(category)
            and _control("MenuParent").text == Book.SETTINGS[category][0],
            "The picker and Back label agree on the owner of " + str(sample[0]))
        if not await _press("MenuBack"): return
        check(game.mode == "settings" and game.args.category == category,
            "Back from a direct link returns to " + category)
    game.close_all()


func _dock_options() -> void:
    var dock := preload("res://desktop/window_dock.gd").new()
    dock._setup_shelf()
    root.add_child(dock)
    var list := U.col(dock.bar,U.XS)
    var initial := {}
    list.child_entered_tree.connect(func(button: Button):
        initial[button] = [button.get_theme_stylebox("normal"),button.get_theme_stylebox("focus")])
    var close := dock._option(list,"CloseApp","close","Close app","Super + W",Callable())
    var focus := dock._option(list,"WorkFocus","moon","Focus mode","",Callable(),true)
    for button: Button in [close,focus]:
        var face := button.get_theme_stylebox("normal") as StyleBoxFlat
        var ring := button.get_theme_stylebox("focus") as StyleBoxFlat
        check(initial[button] == [face,ring], button.name + " keeps its first face and focus ring")
        check(face.bg_color == U.background(U.ACTIVE if button == focus else U.FACE)
            and face.border_width_left == U.px(U.BUTTON_TILE_OUTLINE)
            and face.content_margin_left == U.px(U.SM) and ring.expand_margin_left > ring.border_width_left,
            button.name + " uses the choice fill, outline, padding and outer focus ring")
    check(not close.has_node("ChoiceMark") and focus.has_node("ChoiceMark") and focus.get_node("ChoiceMark").visible
        and close.accessibility_name == "Close app    Super + W" and focus.accessibility_name == "Focus mode",
        "Dock options mark only the active choice and announce the shortcut when present")
    dock.free()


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
    var window = _control("PreviewWindow")
    var border := U.color(&"desktop.window_border")
    check(sample.style.border_width_px == 4. and sample.style.corner_radius_px == 12.
        and sample.style.border_color == border and not sample.style.show_shadow,
        "The window preview follows the stock frame and desktop border palette")
    if window:
        var selected: bool = window._selected
        window.highlight(true)
        var active_ink: Color = window._corners.get_shader_parameter("border_color")
        window.highlight(false)
        var inactive_ink: Color = window._corners.get_shader_parameter("border_color")
        window.highlight(selected)
        check(active_ink == border and inactive_ink != active_ink,
            "Focusing a window restores the full desktop border color")
    var bounds := _control("WindowExample").get_global_rect()
    check(game.ui.overlay.get_global_rect().encloses(bounds),"Window preview fits inside the viewport")
    var settings: Rect2 = sample._book.sheet.get_global_rect()
    if sample._slot.visible:
        check(settings.encloses(bounds),"Inline window preview stays inside the menu")
    else:
        check(bounds.position.x > settings.end.x and bounds.size.x >= U.px(U.LIMIT)+U.px(U.NORMAL)
            and is_equal_approx(bounds.size.y,settings.size.y) and is_equal_approx(bounds.position.y,settings.position.y),
            "The window preview has room for its toolbar and aligns beside the whole menu")
    var picker := _control("PreviewSource")
    var ring: StyleBoxFlat = picker.get_theme_stylebox("focus")
    var face: StyleBoxFlat = picker.get_theme_stylebox("normal")
    check(ring.expand_margin_left > ring.border_width_left
        and ring.corner_radius_top_left == face.corner_radius_top_left + ring.expand_margin_left,
        "Keyboard highlight clears the button and follows its corners")
    var editor = _control("StockScroll").get_parent()
    var row = editor._visible_rows["desktop.windows.border_width_px"]
    var slider = row.find_children("*","HSlider",true,false)[0]
    var original: float = slider.value
    slider.value = 8 if original!=8 else 4
    check(sample.style.border_width_px==slider.value and not _control("StockApply").disabled,
        "Staged border width updates the preview before Apply")
    check(window != null and window.get_script() == preload("res://desktop/flat_window.gd")
        and window.id == -1 and window._texture != null and window.source.has_area()
        and window.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_DISABLED,
        "Appearance uses the desktop renderer and a real read-only surface")
    check(window != null and window._border == slider.value
        and window._corners.get_shader_parameter("border_width") == slider.value,
        "The desktop corner shader uses the pending border width")
    slider.value = original
    var shadow = editor._visible_rows["desktop.windows.shadow_opacity"]
    var opacity = shadow.find_children("*","HSlider",true,false)[0]
    var saved_opacity: float = opacity.value
    opacity.value = .68
    check(is_equal_approx(sample.style.shadow_opacity,.68),"Preview opacity as a fraction of full shadow")
    check(window != null and is_equal_approx(window._appearance.shadow_opacity,.68),
        "The production shadow uses the pending opacity")
    opacity.value = saved_opacity
    if not await _press("MenuBack"): return
    if game.feeds.nested and not await _press("DoneWindowSettings"): return
    check(game.mode == "settings" and game.args.category == "desktop", "Window settings return to Desktop")
    if not await _press("OpenDockSettings"): return
    if game.feeds.nested:
        var dock = game.monitors.workspace.dock
        var shown := _control("ShownDockItems")
        var height: float = dock.bar.size.y
        check(dock.app_titles == "auto" and not dock.compact and not dock.full_width,
            "A fresh dock keeps the floating shape and fits window names")
        if not await _press("dock_density1") or not await _press("dock_width1"): return
        await create_timer(.35).timeout
        check(dock.compact and dock.full_width and dock.bar.size.y < height
            and absf(dock.size.x - dock.bar.size.x - U.px(U.SM)*2) <= 1.,
            "Compact and Full width take effect together in the live preview")
        check(db.prefs("settings").get("dock_density") == "compact" and db.prefs("settings").get("dock_width") == "full"
            and shown == _control("ShownDockItems"), "Changing size persists without rebuilding the reorder lanes")
        if not await _press("dock_width0") or not await _press("dock_density0"): return
        if not await _press("dock_position1"): return
        check(dock.edge == "bottom", "Move the live dock to the bottom")
        if not await _press("dock_visibility1"): return
        check(dock.visibility_mode == "overlay", "Select overlay mode")
        if not await _press("dock_visibility2"): return
        check(dock.visibility_mode == "auto_hide", "Select auto-hide")
        if not await _press("dock_position0"): return
        check(dock.edge == "top", "Move the live dock to the top")
        var before: int = dock.items.count("divider")
        var tools := game.ui.overlay.find_child("DockSeparators",true,false) as HFlowContainer
        check(tools and tools.find_child("AddDockDivider",true,false) and tools.find_child("AddDockSplitter",true,false),
            "Dock separators stay together outside the hidden items list")
        if not await _press("AddDockDivider"): return
        check(dock.items.count("divider") == before + 1, "Add a divider to the dock")
        if not await _press("ResetDockItems"): return
        check(dock.items.count("divider") == before, "Restore the dock")
        if not await _press("DoneDockSettings"): return
    else:
        check(game.mode == "stock_settings" and game.args.get("sections") == ["desktop.dock"]
            and _control("StockSearch") != null, "Edit dock defaults on a host without live desktop windows")
        if not await _press("MenuBack"): return
    check(game.mode == "settings" and game.args.category == "desktop", "Dock settings return to Desktop")
    var categories := _control("SettingsCategory") as OptionButton
    categories.item_selected.emit(Book.SETTINGS.keys().find("hud"))
    await process_frame
    check(game.args.category == "hud", "Pick Island HUD from the category list")
    if not await _press("OpenHudAnimation"): return
    var scroll := _control("SettingsScroll")
    var sheet := _control("OptionsPage")
    for name in ["HudMotionPreview", "HudMotionDefaults", "HudMotionShortcuts", "HudMotionDone"]:
        var action := _control(name)
        check(action and not scroll.is_ancestor_of(action) and sheet.get_global_rect().encloses(action.get_global_rect()),
            name + " can be used without scrolling")
    if not await _press("HudMotionStyle1"): return
    check(_control("HudMotion_stagger_ms").editable, "Center first enables stagger")
    if not await _press("HudMotionPreview"): return
    var demo: Tween = game.modules.options.hud_animation._demo
    check(demo and demo.is_running(), "Preview animates inside the menu")
    if not await _press("HudMotionDefaults"): return
    check(Motion.preferences(game.db.settings.hud_animation) == Motion.DEFAULTS, "Reset the motion settings")
    if not await _press("HudMotionDone"): return
    check(game.mode == "settings" and game.args.category == "hud", "HUD animation returns to Island HUD")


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
            var client = game.plugins.plugin(entry.id).client
            if not client.preview:
                check(false, "Never change a real network preference during the desktop test")
                return
            for frame_number in range(60):
                if client.preferences.has("accept-dns") and not client.refreshing(): break
                await process_frame
            if not client.preferences.has("accept-dns"):
                check(false, "Load the sample preferences")
                return
            var previous: bool = client.preferences["accept-dns"]
            if not await _press("TailscalePref_accept-dns"): return
            for frame_number in range(60):
                if not client.busy and client.preferences.get("accept-dns") != previous: break
                await process_frame
            check(client.preferences.get("accept-dns") == (not previous),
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
    OS.set_environment("NOOKEN_GAME_CONFIG", config)
    root.size = Vector2i(1920, 1080)
    await boot(folder.path_join("island"))
    game.force_input = true
    _dock_options()
    if game.feeds.nested:
        var space = game.monitors.workspace
        check(space.dock.edge == "top" and space.dock.visibility_mode == "reserved" and space.dock.reserved_height() > 0.,
            "A fresh desktop reserves space for the dock at the top")
    var tailnet := preload("res://qa/fixtures/tailscale_preview_service.gd").new()
    tailnet.setup(game.plugins)
    check(game.plugins.set_enabled("puffin.tailscale", true).is_empty(), "Enable Tailscale with sample devices")
    # Target the canvas directly. A minimum OS window size can mask compact layouts.
    for canvas in [Vector2(1920, 1080), Vector2(1366, 768), Vector2(580, 510)]:
        U.apply_theme("dark" if canvas.x == 1366 else "light")
        game.ui.overlay.size = canvas
        print("Desktop preferences at ", canvas)
        await _direct_links()
        await _desktop()
        game.close_all()
        await _plugins()
        game.close_all()
    await done()
