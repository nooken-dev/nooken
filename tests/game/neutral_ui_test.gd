extends "res://qa/ui_test.gd"
## Install Neutral UI through the game's ZIP picker and exercise the live Paint controls.
const U := preload("res://ui/paint.gd")
const Settings := preload("res://ui/settings/settings_view.gd")
const Samples := preload("res://qa/fixtures/sample_addons.gd")
const ID := Samples.NEUTRAL_UI
const MENUS := {"bag": "PocketsWindow", "build_catalog": "BuildCatalogWindow", "islands": "TravelDirectory",
    "search": "PropSearchWindow", "devices": "OptionsPage", "help": "OptionsPage", "app_library": "AppLibrary"}
const SIZES := [Vector2i(1920, 1080), Vector2i(1000, 654)]


func exercise() -> void:
    var profile := profile_root().path_join("neutral-ui-%d-%d" % [Time.get_ticks_usec(), randi()])
    root.size = SIZES[0]
    await boot(profile)
    game.force_input = true
    var stock_font := U.font().get_font_name()
    var samples := Samples.new()
    var problem := samples.attach(game)
    check(problem.is_empty(), "Use the isolated Install from ZIP picker")
    if not problem.is_empty():
        await done()
        return
    game.open("settings", {"category": "integrations"})
    for control: String in ["OpenPlugins", "InstallPlugin", "InstallNeutralUiZip"]:
        if not await _press(control):
            await done()
            return
    var feedback := _control("PluginFeedback") as Label
    check(not _entry().is_empty(), "Install the ZIP. " + (feedback.text if feedback else ""))
    if not await _press(_plugin_button()):
        await done()
        return
    check(not _entry().get("enabled", true) and U.Interface.active_id().is_empty(), "The ZIP installs without approval")
    check(_entry().get("permissions", []).size() == 2 and _entry().get("has_interface", false),
        "Plugin details discloses presentation access")
    if not await _press("TogglePlugin"):
        await done()
        return
    check(U.Interface.active_id() == ID and U.font().get_font_name().contains("Geist")
        and U.heading_font().get_font_name().contains("Geist"), "Approval applies Geist to shared text and titles")
    for size: Vector2i in SIZES:
        root.size = size
        for appearance: String in ["light", "dark"]:
            await _appearance(appearance, size)
    await _compact_picker()

    samples.detach()
    game.close_all()
    await game.shutdown()
    game.queue_free()
    db = null
    await _settle()
    await boot(profile)
    game.force_input = true
    check(U.Interface.active_id() == ID and _entry().get("active", false), "Reopening the island restores theme approval")
    game.open("plugin_details", {"plugin": ID})
    if await _press("TogglePlugin"):
        check(U.Interface.active_id().is_empty() and U.font().get_font_name() == stock_font,
            "Disabling the theme restores the stock font and recipe")
        if await _press("RemovePlugin") and await _press("ConfirmPluginRemoval"):
            check(_entry().is_empty(), "Removing the theme removes the installed ZIP")
    await done()


func _appearance(appearance: String, size: Vector2i) -> void:
    var dark := appearance == "dark"
    game.modules.options.set_theme_index(0 if dark else 1)
    check(root.size == size, "Render the requested viewport %s" % size)
    check(U.background(U.PAPER) == Color("0a0a0a" if dark else "ffffff") and
        U.foreground(U.INK) == Color("fafafa" if dark else "0a0a0a"), "Resolve Neutral background and foreground in " + appearance)
    check(U.px(U.R_CONTROL) == 8 and U.px(U.R_DIALOG) == 14 and U.px(U.FOCUS) == 3 and
        U.metric(U.REGULAR) == 400 and U.metric(U.HEAVY) == 600, "Resolve the radius scale, focus and Geist weights through Paint")
    var pairs := [[U.foreground(U.INK), U.background(U.PAPER)], [U.foreground(U.SOFT), U.background(U.PAPER)],
        [U.foreground(U.SOFT), U.background(U.WHITE)], [U.foreground(U.ACTIVE_INK), U.background(U.ACTIVE)],
        [U.foreground(U.ACTIVE_INK), U.background(U.DANGER_FILL)],
        [U.foreground(&"button_disabled_text"), U.background(&"button_disabled_background")]]
    for pair: Array in pairs:
        check(U.Palette._contrast(pair[0], pair[1]) >= 4.5, "Text meets 4.5:1 in %s at %s (%s)" % [appearance, size, pair])
    for surface: StringName in [U.PAPER, U.WHITE, U.FOG]:
        check(U.Palette._contrast(U.background(&"button_focus"), U.background(surface)) >= 3.0,
            "Keyboard focus meets 3:1 on %s in %s" % [surface, appearance])

    game.close_all()
    game.open("settings", {"category": "environment"})
    await _settle()
    for category: String in Settings.CATEGORIES:
        if game.args.get("category") != category and not await _press("Settings" + category.capitalize()):
            break
        check(game.args.get("category") == category and _fits("OptionsPage"),
            "Settings %s fits in %s at %s" % [category, appearance, size])
        var destination := _control("Settings" + category.capitalize()) as Button
        check(destination and destination.self_modulate == Color.WHITE and
            U.Palette._contrast(destination.get_theme_color("font_color"),
                (destination.get_theme_stylebox("normal") as StyleBoxFlat).bg_color) >= 4.5,
            "The %s category stays legible after keyboard activation in %s" % [category, appearance])
        if category == "environment":
            var choice := _control("lighting0") as Button
            if choice:
                choice.grab_focus()
                check(choice.has_focus() and (choice.get_theme_stylebox("focus") as StyleBoxFlat).border_width_top == 3,
                    "Settings choice draws its keyboard ring")
        await _snap(appearance, "settings-" + category)

    if await _press("QuitGame"):
        check(game.mode == "confirm_quit" and not game.quittable, "Quit still opens a confirmation")
        var danger := _control("ApproveQuit") as Button
        var cancel := _control("CancelQuit") as Button
        _check_action(danger, "danger")
        _check_action(cancel, "accent")
        await _snap(appearance, "confirm-quit")
        if await _press("CancelQuit"):
            check(game.args.get("category") == "system", "Cancel restores System")

    for route: String in MENUS:
        if route == "app_library" and not game.feeds.nested:
            check(not game.pages.has(route), "All apps requires the hosted desktop")
            continue
        game.close_all()
        game.open(route)
        await _settle()
        check(game.mode == route and _fits(MENUS[route]), "%s menu fits in %s at %s" % [route, appearance, size])
        await _snap(appearance, route)


func _check_action(button: Button, token: String) -> void:
    if not button:
        check(false, "Render the " + token + " action")
        return
    var role := "neutral." + token
    var normal := button.get_theme_stylebox("normal") as StyleBoxFlat
    var hover := button.get_theme_stylebox("hover") as StyleBoxFlat
    var pressed := button.get_theme_stylebox("pressed") as StyleBoxFlat
    check(normal.bg_color == U.background(role) and normal.corner_radius_top_left == 8,
        "The %s action uses the Neutral fill and control radius" % token)
    check(U.Palette._contrast(button.get_theme_color("font_color"), normal.bg_color) >= 4.5 and
        U.Palette._contrast(button.get_theme_color("font_hover_color"), hover.bg_color) >= 4.5 and
        U.Palette._contrast(button.get_theme_color("font_pressed_color"), pressed.bg_color) >= 4.5,
        "The %s action text meets 4.5:1 through hover and press" % token)


func _compact_picker() -> void:
    game.close_all()
    game.open("settings", {"category": "environment"})
    await _settle()
    var overlay_size: Vector2 = game.ui.overlay.size
    game.ui.overlay.size = Vector2(550, 510)
    await _settle()
    var picker := _control("SettingsCategory") as OptionButton
    check(picker and picker.is_visible_in_tree() and picker.item_count == Settings.CATEGORIES.size() and
        not _shown("MenuSidebar"), "The compact category picker preserves every Settings destination")
    if picker and picker.is_visible_in_tree():
        picker.grab_focus()
        await keyboard(KEY_ENTER)
        var popup := picker.get_popup()
        if popup.visible:
            popup.set_focused_item(Settings.CATEGORIES.keys().find("integrations"))
            await keyboard(KEY_ENTER)
            await _settle()
        check(game.args.get("category") == "integrations", "Keyboard selection navigates the compact picker")
    game.ui.overlay.size = overlay_size


func _snap(appearance: String, route: String) -> void:
    var output := OS.get_environment("NOOKEN_NEUTRAL_CAPTURES")
    if output.is_empty() or DisplayServer.get_name() == "headless": return
    await RenderingServer.frame_post_draw
    var path := output.path_join("%dx%d-%s-%s.png" % [root.size.x, root.size.y, appearance, route])
    root.get_texture().get_image().save_png(path)


func _plugin_button() -> String:
    return "Plugin_" + ID.validate_node_name()


func _entry() -> Dictionary:
    for entry: Dictionary in game.plugins.list_plugins():
        if entry.id == ID: return entry
    return {}


func _control(id: String) -> Control:
    return game.ui.screen.find_child(id, true, false) as Control


func _shown(id: String) -> bool:
    var control := _control(id)
    return control and control.is_visible_in_tree()


func _fits(id: String) -> bool:
    var control := _control(id)
    return control and control.is_visible_in_tree() and root.get_visible_rect().grow(1).encloses(control.get_global_rect())


func _press(id: String) -> bool:
    await _settle()
    var button := _control(id) as Button
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false, "Reach " + id)
        return false
    button.grab_focus()
    await keyboard(KEY_ENTER)
    await _settle()
    return true


func _settle() -> void:
    for _frame in 4: await process_frame
