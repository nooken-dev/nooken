extends "res://qa/ui_test.gd"
## Use an isolated profile and real viewport inputs. The second pass starts
## a fresh engine with the same profile to check an intentionally empty HUD.
const Motion := preload("res://ui/hud_motion.gd")
const U := preload("res://ui/paint.gd")

func capture(tag: String):
    if DisplayServer.get_name() == "headless":
        await create_timer(.28).timeout
    else:
        await super.capture(tag)

func control(id: String) -> Control:
    return game.ui.screen.find_child(id, true, false)

func press(id: String) -> bool:
    await process_frame
    var node := control(id)
    if not node or not node.is_visible_in_tree():
        check(false, "Visible control " + id)
        return false
    var ancestor := node.get_parent()
    while ancestor:
        if ancestor is ScrollContainer:
            ancestor.ensure_control_visible(node)
            await process_frame
        ancestor = ancestor.get_parent()
    await click(node)
    await process_frame
    return true

func search(text: String) -> void:
    var field := control("FindHudShortcut") as LineEdit
    field.text = text
    field.text_changed.emit(text)
    await process_frame

func check_hud_faces() -> void:
    var bag: Button = game.ui.pocket_btn
    if bag:
        var cap: Control = bag.get_node("Hotkey")
        var plate: StyleBoxFlat = cap.get_theme_stylebox("panel")
        check(plate.bg_color == U.background(U.FRAME_RIM) and plate.border_width_top > 0
            and plate.border_color == U.background(&"hud.keycap_border")
            and cap.get_child(0).text == "I", "Pockets carries an outlined, readable keycap")
    for button: Button in [bag, game.ui.settings_btn]:
        if not button: continue
        var normal: StyleBoxFlat = button.get_theme_stylebox("normal")
        var hover: StyleBoxFlat = button.get_theme_stylebox("hover")
        check(normal.shadow_size > 0 and normal.border_width_top == U.px(U.BUTTON_TILE_OUTLINE)
            and hover.bg_color != normal.bg_color and hover.border_width_top == normal.border_width_top,
            "%s keeps its raised rim on hover" % button.name)
    var settings_face: StyleBoxFlat = game.ui.settings_btn.get_theme_stylebox("normal")
    check(settings_face.border_color == U.background(&"hud.shortcut_border")
        and (not U.Palette.dark or settings_face.border_color == U.background(U.FRAME_RIM)),
        "The stock dark Settings shortcut takes its rim from the dark frame palette")
    var gear := game.ui.settings_btn.find_children("*","TextureRect",true,false)[0] as TextureRect
    check(gear.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR,
        "Settings samples the original antialiased glyph")
    var appearance := "dark" if U.Palette.dark else "light"
    U.apply_theme("dark")
    for button: Button in [game.ui.settings_btn, control("Hud_devices"), control("HudSystemTray"), game.ui.quick_slot(0)]:
        if not button: continue
        var normal: StyleBoxFlat = button.get_theme_stylebox("normal")
        var hover: StyleBoxFlat = button.get_theme_stylebox("hover")
        check(hover.bg_color != normal.bg_color and hover.border_color == normal.border_color,
            "%s tints its dark face and keeps its resting border on hover" % button.name)
        check(button.get_theme_stylebox("focus").border_color != normal.border_color,
            "%s has a separate keyboard focus border" % button.name)
    U.apply_theme(appearance)

func check_centered_icon(button: Control) -> void:
    var picture: TextureRect = button.get_node("ShortcutIcon")
    check(picture.get_global_rect().get_center().distance_to(button.get_global_rect().get_center()) <= .71,
        "%s artwork shares the center of its button" % button.name)

func check_custom_icon() -> void:
    if OS.get_data_dir() != OUT.path_join("data").simplify_path():
        check(false, "Use the disposable HUD data directory for icon overrides")
        return
    var library = game.modules.app_library
    var folder := OS.get_data_dir().path_join("puffin-bay/icons")
    var path := folder.path_join("T3 cOdE.SvG")
    var original: Texture2D = game.ui.badge("app_t3")
    var original_pin: Texture2D = control("HudT3").get_node("ShortcutIcon").texture
    DirAccess.make_dir_recursive_absolute(folder)
    var file := FileAccess.open(path, FileAccess.WRITE)
    if not file:
        check(false, "Write a custom icon into the disposable data directory")
        return
    file.store_string('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
        + '<rect width="64" height="64" fill="red" fill-opacity="0.008"/>'
        + '<rect x="8" y="36" width="30" height="16" fill="red"/></svg>')
    file.close()
    game.open("app_library", {"query":"T3 Code"})
    if library.pending: await library.indexed
    var custom: Texture2D = game.ui.badge("app_t3")
    var card := control("App_t3")
    var pictures := card.find_children("*", "TextureRect", true, false) if card else []
    check(custom != original and custom.get_size() == Vector2(30, 16)
        and not pictures.is_empty() and pictures[0].texture == custom,
        "All apps loads the case-insensitive name match and ignores faint pixels when trimming padding")
    check(control("HudT3").get_node("ShortcutIcon").texture == custom
        and game.monitors.controls.window_icon({"kind":"t3"}) == custom,
        "The existing HUD pin and window picker use the same custom artwork")
    var pin := control("HudT3") as Button
    var artwork := pin.get_node("ShortcutIcon") as TextureRect
    check(pin.get_theme_stylebox("normal").bg_color.a == 0. and artwork.size.is_equal_approx(pin.size),
        "Custom artwork fills its shortcut with a transparent background")
    check(artwork.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS and not artwork.material,
        "User-supplied app artwork keeps standard image sampling")
    game.open("hud_shortcuts",{"corner":"bottom"})
    await create_timer(.26).timeout
    if not await press("HudCustomIconCircles"): return
    pin = control("HudT3") as Button
    artwork = pin.get_node("ShortcutIcon") as TextureRect
    check(pin.get_theme_stylebox("normal").bg_color.a > 0. and artwork.size.x < pin.size.x
        and db.settings.hud_shortcut_appearance.custom_icon_circles,
        "The circle switch immediately frames the same custom artwork")
    if not await press("HudCustomIconCircles"): return
    game.open("app_library",{"query":"T3 Code"})
    if library.pending: await library.indexed
    DirAccess.remove_absolute(path)
    await keyboard(KEY_F5)
    if library.pending: await library.indexed
    check(game.ui.badge("app_t3") == original and control("HudT3").get_node("ShortcutIcon").texture == original_pin,
        "F5 restores the original artwork after removing the override")
    game.close_all()

func check_orientation_and_size() -> void:
    const BOTTOM_FIRST := "Hud_browser"
    var bottom_next := "Hud_selected_agent" if game.feeds.nested else "HudT3"
    var first := control(BOTTOM_FIRST).get_global_rect()
    var second := control(bottom_next)
    var next := second.get_global_rect()
    var base := clampf(game.ui.play.size.x / 1920., .8, 1.) * 66.
    check(first.size == Vector2.ONE * roundf(base) and is_equal_approx(first.position.y,next.position.y),
        "App Shortcuts start at the responsive reference size in a bottom row")
    check(game.ui.pocket_btn.get_node("Hotkey").get_child(0).text == "I",
        "Pockets displays its active key binding")

    game.open("hud_shortcuts",{"corner":"top"})
    await create_timer(.26).timeout
    if not await press("HudDirection1") or not await press("HudDone"): return
    await create_timer(.3).timeout
    var top := control("ToggleVisor").get_global_rect().get_center()
    var pocket: Vector2 = game.ui.pocket_btn.get_global_rect().get_center()
    var settings: Rect2 = game.ui.settings_btn.get_global_rect()
    var first_pin: Rect2 = game.ui.pocket_btn.get_global_rect()
    check(is_equal_approx(top.x,pocket.x) and top.y > pocket.y
        and is_equal_approx(first_pin.end.x,settings.end.x) and first_pin.position.y >= settings.end.y,
        "Vertical Devices extend down from the outer edge below Settings")

    game.open("hud_shortcuts",{"corner":"bottom"})
    await create_timer(.26).timeout
    if not await press("HudDirection1") or not await press("HudDone"): return
    await create_timer(.3).timeout
    first = control(BOTTOM_FIRST).get_global_rect()
    next = control(bottom_next).get_global_rect()
    check(is_equal_approx(first.position.x,next.position.x) and first.position.y > next.position.y,
        "Vertical App Shortcuts grow up from the bottom corner")

    game.open("hud_shortcuts",{"corner":"top"})
    await create_timer(.26).timeout
    if not await press("HudDirection0"): return
    var slider := control("HudIconSize") as HSlider
    slider.value = 140
    if not await press("HudDone"): return
    await create_timer(.3).timeout
    top = control("ToggleVisor").get_global_rect().get_center()
    pocket = game.ui.pocket_btn.get_global_rect().get_center()
    check(is_equal_approx(top.y,pocket.y) and db.settings.hud_shortcut_appearance.bottom_direction == "vertical",
        "A horizontal Devices row leaves the bottom direction independent")
    var scaled := roundf(base * 1.4)
    check(control(BOTTOM_FIRST).size.x == scaled and game.ui.pocket_btn.size.x == scaled
        and db.settings.hud_shortcut_appearance.icon_size_percent == 140,
        "Icon size immediately scales artwork and hit targets in both corners")

    game.open("hud_shortcuts",{"corner":"top"})
    await create_timer(.26).timeout
    slider = control("HudIconSize") as HSlider
    if not await press("HudDefaults"): return
    check(slider.value == 100 and game.ui.shortcuts.appearance.bottom_direction == "both"
        and game.ui.shortcuts.appearance.top_direction == "both","Restore defaults resets size and directions")
    await press("HudDone")

func check_overflow() -> void:
    var shortcuts = game.ui.shortcuts
    var saved_pins: Dictionary = shortcuts.pins.duplicate(true)
    var saved_appearance: Dictionary = shortcuts.appearance.duplicate()
    shortcuts.pins.top = ["bag","visor","devices","islands","browser","build"]
    shortcuts.rebuild()
    await process_frame
    var wrap := control("Hud_browser")
    var settings: Rect2 = game.ui.settings_btn.get_global_rect()
    check(wrap != null and is_equal_approx(wrap.get_global_rect().end.x,settings.end.x)
        and wrap.get_global_rect().position.y >= settings.end.y,"Wrapped top shortcuts use the screen edge below Settings")
    shortcuts.pins.top = saved_pins.top
    var pins: Array = ["browser","t3","islands","help","build","devices","media","connections","launcher","settings","watch"]
    shortcuts.pins.bottom = pins.filter(func(id): return shortcuts.actions.has(id))
    shortcuts.appearance.bottom_direction = "vertical"
    shortcuts.appearance.icon_size_percent = 160
    shortcuts.rebuild()
    await process_frame
    var rail := control("HudBottom")
    var more := control("HudMore_bottom") as Button
    check(not rail is ScrollContainer and more != null and rail.get_global_rect().encloses(more.get_global_rect()),
        "An overfull vertical HUD shows a full More button and has no scrollbar")
    if more:
        await click(more)
        var grid := control("HudOverflowGrid")
        var browser := control("HudOverflow_browser") as Button
        var t3 := control("HudOverflow_t3") as Button
        var devices := control("HudOverflow_devices") as Button
        check(grid != null and browser != null and t3 != null and devices != null and browser.is_visible_in_tree()
            and devices.is_visible_in_tree() and root.get_visible_rect().encloses(grid.get_global_rect())
            and browser.text.is_empty() and devices.text.is_empty() and not devices.accessibility_name.is_empty()
            and is_equal_approx(browser.global_position.y,t3.global_position.y),
            "More opens a bounded icon grid with accessible names for all shortcuts")
        if not grid: return
        var rail_browser: Button = shortcuts.button_for("browser")
        var grid_art := browser.get_node("ShortcutIcon") as TextureRect
        var rail_art := rail_browser.get_node("ShortcutIcon") as TextureRect
        var grid_face := browser.get_theme_stylebox("normal") as StyleBoxFlat
        var rail_face := rail_browser.get_theme_stylebox("normal") as StyleBoxFlat
        check(browser.size == rail_browser.size and grid_art.size == rail_art.size and grid_art.texture == rail_art.texture
            and grid_face.corner_radius_top_left == rail_face.corner_radius_top_left
            and grid_face.border_width_top == rail_face.border_width_top,
            "The grid and rail share the same tile and artwork dimensions")
        check(grid.get_theme_stylebox("panel").get_margin(SIDE_LEFT) >= U.px(U.XL),"The grid uses the shared extra-large inset")
        var symbol_width := roundi(U.px(U.ICON_LG) * clampf(game.ui.play.size.x / 1920.,.8,1.) * shortcuts.icon_scale())
        for id: String in ["islands","media","connections"]:
            var glyph := control("HudOverflow_" + id).get_node("ShortcutIcon") as TextureRect
            check(glyph.size == Vector2.ONE * symbol_width and glyph.texture == U.glyph_texture(shortcuts.actions[id][1],U.INK),
                "%s uses the shared centered Ink glyph dimensions" % id)
        var entrance := grid.get_parent() as Control
        check(entrance.modulate.a < 1.,"The icon grid fades in on open")
        await keyboard(KEY_TAB)
        check(grid.is_ancestor_of(root.gui_get_focus_owner()),"Tab stays inside the shortcut grid")
        await create_timer(.25).timeout
        await keyboard(KEY_ESCAPE)
        check(not game.mode and more.has_focus() and not control("HudOverflowGrid"),
            "Escape dismisses More and restores focus to its button")
        check(is_instance_valid(grid) and grid.get_parent().mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_DISABLED,
            "The closing grid fades out with input disabled")
        await keyboard(KEY_ENTER)
        await hit(Vector2(2.,root.get_visible_rect().size.y * .5),MOUSE_BUTTON_LEFT)
        check(not control("HudOverflowGrid") and not game.stage.footpath.active,"Clicking outside dismisses More without walking")
        await keyboard(KEY_ENTER)
        if control("HudOverflow_devices"):
            await click(control("HudOverflow_devices"))
            check(game.mode == "devices" and not control("HudOverflowGrid"),"Selecting a shortcut closes More and opens its page")
            game.close_all()
            await create_timer(.3).timeout
        else: check(false,"Enter reopens More from its focused shortcut")
        var saved_motion := U.reduced_motion
        U.reduced_motion = true
        await press("HudMore_bottom")
        grid = control("HudOverflowGrid")
        check(grid != null and grid.get_parent().modulate.a == 1.,"Reduce motion opens the icon grid instantly")
        await keyboard(KEY_ESCAPE)
        check(not is_instance_valid(grid),"Reduce motion closes the icon grid instantly")
        U.reduced_motion = saved_motion
    if "--capture-overflow" in OS.get_cmdline_user_args():
        shortcuts.appearance.top_direction = "vertical"
        var mode := "dark" if U.Palette.dark else "light"
        for theme: String in ["light","dark"]:
            U.apply_theme(theme)
            shortcuts.rebuild()
            await capture("hud-vertical-%s-%d" % [theme,root.size.x])
            await press("HudMore_bottom")
            await capture("hud-overflow-%s-%d" % [theme,root.size.x])
            await keyboard(KEY_ESCAPE)
        U.apply_theme(mode)
    shortcuts.pins = saved_pins
    shortcuts.appearance = saved_appearance
    shortcuts.rebuild()
    await process_frame
    check(not control("HudMore_bottom"),"The More button disappears when every shortcut fits")

func exercise() -> void:
    var folder := OS.get_environment("PUFFIN_WORKSPACE_QA")
    if not OS.is_debug_build() or not folder.is_absolute_path() or not folder.get_file().begins_with("workspace."):
        quit(2)
        return
    OUT = folder + "/"
    await boot(folder.path_join("hud-test"))
    if "--restore-hud" in OS.get_cmdline_user_args():
        await restore()
    else:
        await customize()
    await done()

func customize() -> void:
    check(control("ToggleVisor") != null and game.ui.pocket_btn != null, "A new profile has its top shortcuts")
    var shortcuts = game.ui.shortcuts
    if game.feeds.nested:
        check(shortcuts.pins.bottom == ["browser","selected_agent","build"], "The stock bottom row shows Browser, Harness and Build")
        for id in ["system_panel","launcher"]:
            if shortcuts.actions.has(id): shortcuts.pins.bottom.append(id)
        shortcuts.save()
    check_hud_faces()
    check_centered_icon(game.ui.pocket_btn)
    if control("HudT3"): check_centered_icon(control("HudT3"))
    var bag_art := game.ui.pocket_btn.get_node("ShortcutIcon") as TextureRect
    check(bag_art.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS and bag_art.material is ShaderMaterial,
        "The Pockets badge retains illustrated detail and mipmap smoothing")
    var devices := control("Hud_devices")
    if devices:
        var monitor := devices.get_node("ShortcutIcon") as TextureRect
        check(monitor.texture == U.glyph_texture("desktop",U.INK) and monitor.size.x <= U.px(U.ICON_LG),
            "Devices uses the compact monitor glyph in the HUD")
        check(monitor.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR, "Devices uses sharp line sampling")
        check_centered_icon(devices)
    var tray := control("HudSystemTray")
    if tray:
        var sliders := tray.get_node("ShortcutIcon") as TextureRect
        check(sliders.texture == U.glyph_texture("sliders",U.INK) and sliders.size.x <= U.px(U.ICON_LG),
            "System tray uses the compact sliders glyph in the HUD")
        check(sliders.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR, "System tray uses sharp line sampling")
        check_centered_icon(tray)
    var browser := control("Hud_browser")
    game.ui.refresh_bar()
    await process_frame
    await process_frame
    check(is_instance_valid(browser) and browser == control("Hud_browser"),
        "An inventory update keeps stable shortcut targets under the pointer")
    var expected := roundf(clampf(game.ui.play.size.x / 1920., .8, 1.) * 66.)
    check(game.ui.pocket_btn.size == Vector2.ONE * expected,
        "Pockets uses the responsive shortcut size")
    await check_orientation_and_size()
    await check_overflow()
    if game.feeds.nested: await check_custom_icon()
    await hit(control("ToggleVisor").get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
    await create_timer(.3).timeout
    check(game.mode == "hud_shortcuts" and not game.monitors.wearing_visor(),
        "Right-click edits the top corner without activating the headset")
    if game.mode != "hud_shortcuts": return
    await capture("editor")
    if not await press("HudRemove_bag"): return
    if not await press("HudRemove_visor"): return
    await search("browser")
    if not await press("HudAdd_browser"): return
    if not await press("HudEarlier_browser"): return
    check(db.prefs("settings").hud_shortcuts.top == ["browser","devices"], "Save custom order by action ID")
    await press("fps")
    if not await press("HudTab_bottom"): return
    if game.feeds.nested:
        if not await press("HudRemove_launcher"): return
        await search("calculator")
        if not await press("HudAdd_app_calculator"): return
    if not await press("HudDone"): return
    check(not game.ui.pocket_rect().has_area() and not control("ToggleVisor"), "Removed icons leave no invisible targets")
    check(game.modules.options._fps.visible, "FPS can be enabled from the editor")
    await keyboard(KEY_V)
    check(game.monitors.wearing_visor(), "Headset key works without its shortcut")
    await keyboard(KEY_I)
    check(game.mode == "bag", "Pockets key works without its drop target")
    game.close_all()
    if not await press("Hud_browser"): return
    check(game.mode == "browser", "New shortcut opens its page")
    game.close_all()
    if game.feeds.nested:
        check((control("HudSystemTray") != null) == game.ui.shortcuts.actions.has("system_panel")
            and not control("HudLauncher"), "Tray and launcher are independent")
        if not await press("Hud_app_calculator"): return
        for i in 150:
            if game.feeds.info(game.monitors.selected).get("state") == "live": break
            await create_timer(.05).timeout
        var slot: int = game.monitors.selected
        var info: Dictionary = game.feeds.info(slot)
        check(info.get("kind") == "calculator" and info.get("state") == "live", "Pinned Linux app opens in the current desk")
        if info.get("state") == "live" and info.get("kind") == "calculator":
            await check_dock(slot)
            game.feeds.close_app(slot)
        await create_timer(.65).timeout
        game.monitors.leave()
    await capture("custom")
    await hit(control("HudT3").get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
    await create_timer(.25).timeout
    if not await press("HudClearCorner"): return
    check(db.settings.hud_shortcuts.bottom.is_empty() and db.settings.hud_shortcuts.top.size() == 2,
        "Clear only the right-clicked corner")
    await press("HudClearAll")
    await press("HudDone")
    check(empty_hud(), "Remove all hides both shortcut groups and frame rate")
    await capture("empty")
    await check_window_entrance()
    await customize_animation()

func check_window_entrance() -> void:
    var ui = game.ui
    if game.feeds.nested:
        var finder = game.modules.quick_find
        game.open("launcher")
        var entry: Tween = ui._window_entry
        var shell: Control = ui._window_panel
        check(entry != null and finder.query.has_focus() and ui.overlay.modulate.a < 1. and shell.scale.x < 1.,
            "The Launcher animates while its query is ready for typing")
        if entry: entry.custom_step(.09)
        check(ui.overlay.modulate.a > 0. and shell.scale.x < 1., "The Launcher eases into view across frames")
        game.back()
        game.open("launcher")
        await create_timer(.28).timeout
        shell = ui._window_panel
        check(ui.overlay.modulate.a == 1. and shell.scale == Vector2.ONE and finder.query.has_focus(),
            "Quickly reopening the Launcher settles at full size without losing focus")
        var rim: StyleBoxFlat = finder.query.get_theme_stylebox("normal")
        var focus: StyleBoxFlat = finder.query.get_theme_stylebox("focus")
        check(focus.expand_margin_left == 0 and focus.corner_radius_top_left == rim.corner_radius_top_left
            and focus.border_width_top >= rim.border_width_top and focus.border_color != rim.border_color,
            "Launcher focus covers the field rim with one continuous accent")
        var grid: Button = shell.find_child("LaunchGrid", true, false)
        var close: Button = shell.find_child("DismissPalette", true, false)
        check(grid.icon == U.badge_texture("res://assets/badges/all_apps.svg")
            and grid.get_theme_constant("icon_max_width") <= grid.size.x - 2 * U.px(U.SNUG),
            "All apps keeps the default badge inside the round frame")
        check(grid.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
            and close.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR and grid.get_theme_stylebox("normal").anti_aliasing,
            "Launcher samples illustrated artwork smoothly and draws the Close glyph directly")
        game.back()
    game.open("settings")
    var settings: Tween = ui._window_entry
    check(settings != null and ui.overlay.modulate.a < 1. and ui._window_panel.scale.x < 1.,
        "In-game windows open with a shared eased entrance")
    game.close_all()
    check(ui.overlay.modulate.a == 1. and ui.overlay.get_child_count() == 0,
        "Dismissing an opening window restores the overlay for the next page")
    game.open("settings")
    ui._window_entry.custom_step(.23)
    game.close_all()
    var leaving: Control = ui._leaving
    check(is_instance_valid(leaving) and leaving.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_DISABLED
        and ui.overlay.get_child_count() == 0, "A closing sheet releases mouse and keyboard focus immediately")
    game.open("bag")
    await create_timer(.28).timeout
    check(not is_instance_valid(leaving) and game.mode == "bag" and ui._window_panel.scale == Vector2.ONE
        and ui.overlay.modulate.a == 1., "An interrupted dismissal cannot affect the next screen")
    game.close_all()
    await create_timer(.24).timeout
    check(not is_instance_valid(ui._leaving), "The exit disposes the previous sheet after easing out")
    U.reduced_motion = true
    game.open("settings")
    check(not ui._window_entry and ui.overlay.modulate.a == 1., "Reduced motion opens immediately")
    game.close_all()
    check(not is_instance_valid(ui._leaving), "Reduced motion closes immediately")
    U.reduced_motion = false
    db.settings.hud_animation = {"style":"fade"}
    game.open("settings")
    check(ui.overlay.modulate.a < 1. and ui._window_panel.scale == Vector2.ONE, "Fade opens the window without resizing it")
    game.close_all()
    db.settings.hud_animation.style = "instant"
    game.open("settings")
    check(not ui._window_entry and ui.overlay.modulate.a == 1. and ui._window_panel.scale == Vector2.ONE,
        "Instant opens the window immediately")
    game.close_all()
    db.settings.erase("hud_animation")

func check_dock(slot: int) -> void:
    var desk = game.monitors
    var space = desk.workspace
    var dock = space.dock
    await create_timer(.28).timeout
    check(dock.edge == "top", "A new profile places the dock at the top")
    var art: TextureRect = dock.bar.find_child("IslandArt",true,false)
    check(art and art.texture and art.texture.get_image().get_used_rect().has_area(),
        "The Island action has a visible palm badge")
    await check_dock_in_place(slot)
    await click(dock.bar.find_child("WindowOptions", true, false))
    check(dock.menu and dock.menu.find_children("*","Button",true,false).size()==4
        and dock.menu.find_child("NiriWindows",true,false)!=null,"Layout only shows the four layouts")
    await keyboard(KEY_ESCAPE)
    await click(dock.active_workspace_button())
    var settings: Control = dock.menu.find_child("WindowSettings", true, false) if dock.menu else null
    if not settings:
        check(false, "Window defaults opens from the computer switcher")
        return
    await click(settings)
    if not await press("dock_position1"): return
    check(dock.edge == "bottom" and db.prefs("settings").dock_position == "bottom", "Selecting Bottom applies and saves the dock position")
    if not await press("DoneWindowSettings"): return
    await create_timer(.28).timeout
    await check_dock_in_place(slot)
    space.toggle_fullscreen(slot)
    var event := InputEventMouseMotion.new()
    event.position = dock.bar.get_global_rect().get_center()
    check(dock.visible and not dock.accepts(event), "The fullscreen app gets pointer input during the dock exit")
    await create_timer(.24).timeout
    check(not dock.visible, "The dock is hidden in fullscreen")
    space.toggle_fullscreen(slot)
    await create_timer(.28).timeout
    check(dock.bar.phase == 0. and dock.accepts(event), "Exiting fullscreen returns the interactive dock to the chosen edge")
    await check_dock_scroll(slot)

func check_dock_scroll(slot: int) -> void:
    var space = game.monitors.workspace
    var dock = space.dock
    var previous: Variant = db.settings.get("dock_items")
    var items := ["workspace"]
    for i in ceili(root.get_visible_rect().size.x / 4.): items.append("divider")
    items.append_array(["windows","new"])
    space.set_dock_items(items)
    await create_timer(.2).timeout
    var scroll := dock.bar.find_child("DockScroll",true,false) as ScrollContainer
    check(scroll != null and root.get_visible_rect().encloses(dock.bar.get_global_rect())
        and dock.bar.size.x <= root.get_visible_rect().size.x * dock.MAX_WIDTH_FRACTION,
        "An oversized dock stays within its width limit")
    if scroll:
        await hit(scroll.get_global_rect().get_center(),MOUSE_BUTTON_WHEEL_DOWN)
        check(scroll.scroll_horizontal > 0,"A wheel gesture scrolls the dock")
        var task: Button = dock.bar.find_child("Window%d" % slot,true,false)
        scroll.ensure_control_visible(task)
        await process_frame
        check(scroll.get_global_rect().encloses(task.get_global_rect()) and not task.has_meta("window_label")
            and not task.tooltip_text.is_empty(),"Scrolling reaches the compact app button with its window title")
        await hit(task.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
        check(is_instance_valid(dock.menu) and dock.menu.has_meta("task_slot"),"A scrolled app button still opens window actions")
        dock.dismiss()
    space.set_dock_items(previous)

func check_dock_in_place(slot: int) -> void:
    var desk = game.monitors
    var space = desk.workspace
    var dock = space.dock
    var bar: Control = dock.bar
    var bounds := bar.get_global_rect()
    var task: Button = bar.find_child("Window%d" % slot, true, false)
    if not task:
        check(false, "The dock contains the hosted app")
        return
    var task_bounds := task.get_global_rect()
    desk.leave()
    check(dock.bar == bar and dock.bar.tween == null and bounds == bar.get_global_rect() and task_bounds == task.get_global_rect(),
        "The dock and its controls stay in place on returning to the island")
    await click(task)
    check(space.showing and desk.selected == slot and task_bounds == task.get_global_rect() and dock.bar.tween == null,
        "Focusing an app leaves the dock in place")
    var room: Rect2 = space.room()
    var edge := room.position.y if dock.edge == "top" else room.end.y
    var dock_edge := bounds.end.y if dock.edge == "top" else bounds.position.y
    var edge_px := dock_edge * float(space.density().y)
    check(edge >= edge_px if dock.edge == "top" else edge <= edge_px, "App layout reserves space at the chosen dock edge")
    await hit(task_bounds.get_center(), MOUSE_BUTTON_RIGHT)
    var popup: Control = dock.menu
    check(popup != null and (popup.position.y >= bounds.end.y if dock.edge == "top" else popup.get_rect().end.y <= bounds.position.y),
        "The window actions open toward the middle of the screen")
    dock.apply_config()
    dock.refresh()
    await process_frame
    check(is_instance_valid(popup) and dock.menu == popup and popup.find_child("MinimizeApp", true, false) != null,
        "The same window menu stays open when the dock controls refresh")
    dock.dismiss()

func customize_animation() -> void:
    game.open("settings")
    if not await press("SettingsDesktop"): return
    if not await press("OpenHudAnimation"): return
    var departure := control("HudMotion_exit_ms") as HSlider
    var arrival := control("HudMotion_return_ms") as HSlider
    var stagger := control("HudMotion_stagger_ms") as HSlider
    check(game.mode == "hud_animation" and departure.value == 180 and arrival.value == 220 and not stagger.editable,
        "An existing HUD opens with the original slide timings")
    if not await press("HudMotionStyle1"): return
    departure.value = 320
    arrival.value = 400
    stagger.value = 200
    check(stagger.editable, "Center-first animation enables the stagger timing")
    await capture("hud-animation")
    if not await press("HudMotionPreview"): return
    check(game.modules.options.hud_animation._demo.is_running() and not game.ui.play.visible,
        "Preview runs inside the settings page")
    if not await press("HudMotionDone"): return
    game.close_all()
    await process_frame

    var hud = game.ui
    var middle: Button = hud.quick_slot(2)
    var settings_y: float = hud.settings_btn.global_position.y
    var pocket_y: float = middle.global_position.y
    hud.set_play_visible(false, true)
    var exit: Tween = hud._play_tween
    if not exit:
        check(false, "The configured HUD starts animating")
        return
    exit.custom_step(.1)
    var moving_y := middle.global_position.y
    check(moving_y > pocket_y and is_equal_approx(hud.settings_btn.global_position.y, settings_y),
        "The middle pocket moves before Settings at the screen edge")
    hud.set_play_visible(true, true)
    check(is_equal_approx(middle.global_position.y, moving_y), "Reversing the stagger preserves the current icon position")
    await create_timer(.3).timeout
    check(is_equal_approx(middle.global_position.y, pocket_y) and hud.play.visible,
        "The returning icons settle into their original layout")

func empty_hud() -> bool:
    return not control("HudTop").visible and not control("HudBottom").visible \
        and not game.modules.options._fps.visible and game.ui.quickbar.visible and game.ui.settings_btn.visible

func restore() -> void:
    check(empty_hud(), "A deliberate empty layout survives a new process")
    if game.feeds.nested:
        check(game.monitors.workspace.dock.edge == "bottom", "Dock position survives a new process")
    var preferences := Motion.preferences(db.settings.get("hud_animation"))
    check(preferences == {"style":"center", "exit_ms":320, "return_ms":400, "stagger_ms":200},
        "The animation style and timings survive a new process")
    await keyboard(KEY_ESCAPE)
    await capture("settings")
    if not await press("SettingsDesktop"): return
    if not await press("OpenHudAnimation") or not await press("HudMotionDefaults"): return
    check(Motion.preferences(db.settings.get("hud_animation")) == Motion.DEFAULTS, "Restore defaults resets every animation option")
    if not await press("HudMotionDone"): return
    if not await press("EditHud"): return
    await capture("empty-editor")
    await press("fps")
    await press("HudClearCorner")
    check(not game.modules.options._fps.visible, "Clear top right can remove a standalone frame counter")
    await press("HudDefaults")
    await press("HudDone")
    check(game.ui.shortcuts.button_for("visor").tooltip_text.begins_with("Take off") and game.ui.pocket_rect().has_area(),
        "Reset restores the current visor state and Pockets drop target")
    if game.feeds.nested:
        check(game.ui.shortcuts.pins.bottom == ["browser","selected_agent","build"], "Reset restores the stock bottom row")
    await hit(game.ui.shortcuts.button_for("visor").get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
    await create_timer(.25).timeout
    for id in ["browser","watch","connections","settings","islands","help"]:
        await search(id)
        if not await press("HudAdd_" + id): return
    await press("HudTab_bottom")
    for id in ["settings","browser","watch"]:
        await search(id)
        if not await press("HudAdd_" + id): return
    await press("HudDone")
    await capture("expanded")
    check_hud_faces()
    var bounds := root.get_visible_rect()
    var top := control("HudTop").get_global_rect()
    var bottom := control("HudBottom").get_global_rect()
    var pockets: Rect2 = game.ui.quickbar.get_global_rect()
    check(bounds.encloses(top) and bounds.encloses(bottom) and not top.intersects(bottom)
        and not bottom.intersects(pockets) and not top.intersects(pockets), "Extra shortcuts fit without covering the inventory")
    if game.feeds.nested:
        check(game.ui.pockets_on_top() and game.ui.quickbar.get_parent() == game.ui.play_top
            and pockets.end.y < bounds.get_center().y, "Auto pockets sit at the top while the dock is at the bottom")
    var shortcuts = game.ui.shortcuts
    var ordered: Array = shortcuts.pins.top
    var end_of_row: Rect2 = shortcuts.button_for(ordered[3]).get_global_rect()
    var first_extra: Rect2 = shortcuts.button_for(ordered[4]).get_global_rect()
    var second_extra: Rect2 = shortcuts.button_for(ordered[5]).get_global_rect()
    check(is_equal_approx(end_of_row.end.x,first_extra.end.x)
        and is_equal_approx(first_extra.end.x,second_extra.end.x)
        and first_extra.position.y > end_of_row.end.y and second_extra.position.y > first_extra.end.y,
        "The first four shortcuts form a row and overflow stacks down its right edge")
    check(control("Hud_browser").get_global_rect().get_center().y > bounds.get_center().y,
        "Pinning in the other corner moves the existing shortcut")
