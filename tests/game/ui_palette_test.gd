extends SceneTree
## Exercise every TOML color individually, then save a pink palette into a running island.
const App := preload("res://runtime/island.gd")
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const Worker := preload("res://world/worker_walk.gd")
const WorkerTag := preload("res://ui/worker_tag.gd")
const FieldKit := preload("res://world/people/field_kit.gd")
const Packages := preload("res://qa/fixtures/plugin_packages.gd")
const PINK := Color("ff1493")
const PAGES := [
    "bag", "settings", "visual_effects", "stock_settings", "plugins", "plugin_details", "hud_shortcuts", "hud_animation", "help", "watch", "tailscale", "player_characters",
    "build", "islands", "region_form", "computer", "quick_find", "organize", "archive", "devices",
    "board", "drawer", "confirm_quit", "connections",
    "app_library", "window_settings", "dock_settings", "system_panel", "sound_detail",
]
const WORKSPACE_PAGES := ["app_library","window_settings","dock_settings"]
const PAGE_ARGS := {"computer": {"id": "shore"}, "plugin_details": {"plugin": Packages.ROBOT}}
const BUTTON_INK := {"normal":&"font_color", "hover":&"font_hover_color", "pressed":&"font_pressed_color",
    "hover_pressed":&"font_hover_pressed_color", "focus":&"font_focus_color", "disabled":&"font_disabled_color"}

var _failures := 0
var _role_checks := 0
var _visible_checks := 0
var _contrast_checks := 0


func _initialize() -> void:
    _exercise.call_deferred()


func _exercise() -> void:
    var folder := ProjectSettings.globalize_path("user://").path_join("palette-qa-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(folder)
    var patch := folder.path_join("game.local.toml")
    OS.set_environment("NOOKEN_GAME_CONFIG_SOURCE",Config.MASTER)
    OS.set_environment("NOOKEN_GAME_CONFIG",patch)
    _dynamic_colors()
    _metric_snapshots()
    _binding_cleanup()
    var app := App.new()
    app.qa_path = folder.path_join("save")
    root.add_child(app)
    await app.started
    var tailnet := preload("res://qa/fixtures/tailscale_preview_service.gd").new()
    tailnet.setup(app.plugins)
    for id in ["nooken.tailscale"]:
        if app.plugins.list_plugins().any(func(entry): return entry.id == id):
            _check(app.plugins.set_enabled(id,true).is_empty(),"Enable " + id + " for palette coverage")
    # the QA playable rig inherits Paint, so the stock color probe reaches its action.
    var sample_issue: String = app.plugins.install_package(Packages.ROBOT_ZIP)
    _check(sample_issue.is_empty(),"Install the QA playable rig for palette coverage. " + sample_issue)
    if sample_issue.is_empty():
        sample_issue = app.plugins.set_enabled(Packages.ROBOT,true)
        _check(sample_issue.is_empty(),"Enable the QA playable rig for palette coverage. " + sample_issue)
    var defaults := Config.bundled_values()
    if not defaults.get("ui",{}).has("palette"):
        printerr("FAIL Parse the complete palette from bundled fragments")
        quit(1)
        return
    _check(Config.color_value("ui.colors","primary") is Color,"Load the palette fragment at startup")
    for key in ["launcher","all_apps","settings","help","close","dock_island","dock_office"]:
        var path := "res://assets/badges/%s.svg" % key
        var texture: Texture2D = app.ui.badge(key)
        _check(texture == U.badge_texture(path) and U.Badges._badges.has(path),
            "Resolve the %s badge through the game UI" % key)
    await _theme_notifications(app)
    _preview_switches(app)
    await _audit_stock(app,folder)
    _accent_states(app,defaults.ui.colors)
    var modes: Dictionary = defaults.ui.palette
    var pink_variables := {}
    var steps := PackedStringArray()
    for mode: String in ["light","dark"]:
        U.Palette.apply(mode)
        var roles: Dictionary = modes.shared.duplicate(true)
        Config._merge_tables(roles,modes[mode])
        _color_roles(roles,"ui.palette."+mode,"",steps,pink_variables)
    app.db.settings.app_theme = "light"
    U.apply_theme("light")
    # Flush the accent sweep's queued repaints before timing the first live edit.
    await process_frame
    await _variable_reload(app,patch)
    await _metric_reload(app,patch,defaults.ui.metrics)

    var button := U.button(app.ui.overlay,"Palette probe")
    const PHONE_BADGE := "res://assets/badges/phone.svg"
    var badge: Texture2D = U.badge_texture(PHONE_BADGE)
    var hover: StyleBoxFlat = button.get_theme_stylebox("hover")
    _check(not _pink(hover.bg_color),"The stock button hover is distinct from the test color")
    var edits := PackedStringArray(["[ui.colors]"])
    for name: String in pink_variables:
        edits.append('%s = "%s"' % [name,pink_variables[name]])
    edits.append_array(steps)
    _check(_save_patch(patch,"\n".join(edits)),"Save the complete test palette using color variables")
    var deadline := Time.get_ticks_msec()+6000
    while not _pink(hover.bg_color) and Time.get_ticks_msec() < deadline:
        await create_timer(.05,true,false,true).timeout
    _check(_pink(hover.bg_color),"An existing button picks up the new hover paint")
    if badge:
        var image := badge.get_image()
        if DisplayServer.get_name() == "headless":
            image = Image.new()
            image.load_svg_from_string(U.Badges._badges[PHONE_BADGE].rendered)
        else:
            await RenderingServer.frame_post_draw
            image = badge.get_image()
        _check(U.badge_texture(PHONE_BADGE) == badge and _pink_pixels(image,Rect2i(Vector2i.ZERO,image.get_size())) > 5,
            "The existing vector badge repaints from the test palette")
    else: _check(false,"Load a vector badge for the test palette")
    button.queue_free()

    for mode: String in ["light","dark"]:
        app.db.settings.app_theme = mode
        U.apply_theme(mode)
        for page: String in PAGES:
            if not _open_page(app,page): continue
            await process_frame
            _check(app.mode == page and U.Palette.dark == (mode == "dark"),"Navigate to %s in %s appearance" % [page,mode])
            _audit_controls(app.ui.overlay if page != "build" else app.ui.action,page+" "+mode)
            if page == "settings":
                var view = app.modules.options._settings
                for category: String in view.CATEGORIES:
                    view.select(category)
                    await process_frame
                    _audit_controls(app.ui.overlay,"settings " + category + " " + mode)
            if DisplayServer.get_name() != "headless":
                var frame: Image
                var visible := false
                for i in 12:
                    await RenderingServer.frame_post_draw
                    frame = root.get_texture().get_image()
                    if _pink_pixels(frame,Rect2i(Vector2i.ZERO,frame.get_size())) > 20:
                        visible = true
                        break
                    await process_frame
                if not visible: frame.save_png(folder.path_join(page+"-"+mode+".png"))
                _check(visible,"Render the test palette on %s in %s appearance" % [page,mode])
            app.close_all()
            await process_frame

    DirAccess.remove_absolute(patch)
    deadline = Time.get_ticks_msec()+6000
    while _pink(U.color(U.PAPER)) and Time.get_ticks_msec() < deadline:
        await create_timer(.05,true,false,true).timeout
    _check(not _pink(U.color(U.PAPER)),"Removing the color patch restores the normal palette")
    await app.shutdown()
    print("UI PALETTE %d individual colors, %d visible paint checks, %d contrast checks, %d failures" %
        [_role_checks,_visible_checks,_contrast_checks,_failures])
    quit(1 if _failures else 0)


func _dynamic_colors() -> void:
    var stock := U.background(U.PAPER)
    var host := {"shared": {"paper": "#345678", "paper_text": "#123456"}}
    var defaults := {"shared": {"paper": "#56789a"}}
    var overrides := {"qa.tool": {"shared": {"paper_border": "#789abc"}}}
    var role := &"plugins.qa.tool.paper"
    _check(U.color(role) == stock, "Missing plugin paint falls back to a host role")
    U.Palette.set_plugin_colors("qa.tool", defaults, {}, {})
    U.Palette.set_plugin_colors("qa.theme", {}, overrides, host)
    U.Palette.refresh_theme_packages()
    _check(U.background(U.PAPER) == Color("345678") and U.foreground("paper") == Color("123456"),
        "A host theme replaces a previously resolved role by usage")
    _check(U.color(role) == Color("56789a") and U._border(role) == Color("789abc"),
        "Plugin defaults and overrides supersede a previously resolved fallback")
    host.shared.paper = "#cdef0180"
    defaults.shared.paper = "#abcdef"
    overrides["qa.tool"].shared.paper_border = "#fedcba"
    _check(U.color(U.PAPER) == Color("cdef0180") and U.color(role) == Color("abcdef")
        and U._border(role) == Color("fedcba"), "Paint sees in-place edits to all package color tables")
    U.Palette.set_plugin_colors("qa.theme", {}, {}, {})
    U.Palette.refresh_theme_packages()
    _check(U.background(U.PAPER) == stock and U._border(role) == Color("abcdef"),
        "Removing a theme restores host and plugin colors")
    defaults.shared.paper = "#765432"
    _check(U.color(role) == Color("765432"), "Plugin colors stay live without a host theme")
    U.Palette.set_plugin_colors("qa.tool", {}, {}, {})
    _check(U.color(role) == stock, "Removing plugin defaults restores the fallback")
    var calls := []
    var paint := func(usage: String) -> Color:
        calls.append(usage)
        return Color.RED if calls.size() == 1 else Color.BLUE
    _check(U.color(paint) == Color.RED and U.color(paint) == Color.BLUE and U.foreground(paint) == Color.BLUE
        and calls == ["surface", "surface", "text"], "Resolve callable paints afresh for each usage")


func _metric_snapshots() -> void:
    var stock := Config._sections
    var local := Config._local_sections
    var weight := U.metric(U.HEAVY)
    var gap := U.px(U.MD)
    var face := U.plate(U.PAPER,U.R_CONTROL,U.MD,0,0,U.INK,U.BUTTON_OUTLINE,true,"button.primary","hover") as U.Surface
    var ring := U.focus_ring(U.R_CONTROL,U.INK,U.FOCUS,false,"button.primary")
    var inset := U.focus_ring(U.R_CONTROL,U.INK,U.FOCUS,true,"button.primary")
    _check(ring.expand_margin_left == 2 * U.px(U.FOCUS) and inset.expand_margin_left == 0
        and ring.corner_radius_top_left - ring.expand_margin_left == inset.corner_radius_top_left,
        "Construct inner and outer focus outlines with the same corner centers")

    var recipe := {"padding_x": "space_lg", "states": {"hover": {"border_width": "line_select"}}}
    U.set_plugin_appearance("qa.sizing", {}, {}, {
        "metrics": {"space_lg": 18, "line_select": 4, "line_focus": 3, "weight_heavy": 700},
        "interface": {"components": {"button": recipe}},
    })
    _check(U.metric(U.HEAVY) == 700 and face.content_margin_left == 18 and face.border_width_top == 4
        and ring.expand_margin_left == 6 and inset.expand_margin_left == 0 and ring.content_margin_left == 0,
        "Installing an interface updates warm metrics and existing surfaces without a config change")
    recipe.padding_x = "space_sm"
    face.measure()
    _check(face.content_margin_left == U.px(U.SM), "Remeasuring reads an edited component recipe")

    # Like the launch screen, read the next snapshot without a Paint watcher.
    var patch := {
        "ui.metrics": {"space_md": 14, "weight_heavy": 750, "line_rule": 1},
        "ui.sizing": {"spacing_scale": .75, "corner_scale": 0.},
        "ui.paint": {"outline_smoothing_px": 1.75},
    }
    Config._replace_sections(patch, patch)
    _check(U.px(U.LG) == 14 and U.metric(U.LG) == 18 and U.metric(U.HEAVY) == 750,
        "Scale a package size once and honor a local weight before notification")
    face.measure()
    _check(face.content_margin_left == 11 and face.corner_radius_top_left == 0 and face.border_width_top == 1
        and is_equal_approx(face.anti_aliasing_size, 1.75), "Local metrics take precedence over component geometry")
    Config._replace_sections(stock, local)
    _check(U.metric(U.HEAVY) == 700 and U.px(U.LG) == 18, "Dropping the snapshot restores the installed sizes")
    U.set_plugin_appearance("qa.sizing", {}, {})
    _check(U.metric(U.HEAVY) == weight and face.content_margin_left == gap and face.border_width_top == U.px(U.BUTTON_OUTLINE),
        "Removing the interface restores stock sizes on the same surface")


func _binding_cleanup() -> void:
    var live := ColorRect.new()
    var colors := [Color.RED]
    U.bind_appearance(live, ^"color", func(): return colors[0])
    var node := ColorRect.new()
    var style := U.plate(U.PAPER)
    U.bind_color(node, ^"color", U.PAPER)
    var node_id := node.get_instance_id()
    var style_id := style.get_instance_id()
    node.free()
    style = null
    for i in 256:
        U.bind_color(StyleBoxFlat.new(), ^"bg_color", Color.WHITE)
    _check(not U._appearance.has(node_id) and not U._appearance.has(style_id),
        "Registration sweeps release bindings for freed nodes and unreferenced styles")
    colors[0] = Color.BLUE
    U._refresh_appearance()
    _check(live.color == Color.BLUE, "A detached but live target still repaints after a sweep")
    live.free()


func _theme_notifications(app) -> void:
    U.apply_theme("light")
    var shared := U.theme()
    var panel := shared.get_stylebox("panel","PopupMenu") as StyleBoxFlat
    var probe := ColorRect.new()
    app.ui.overlay.add_child(probe)
    U.bind_color(probe,^"color",U.PAPER)
    await process_frame

    var changes: Array[Color] = []
    var record := func(): changes.append(panel.bg_color)
    shared.changed.connect(record)
    var inherited: Array[Color] = []
    probe.theme_changed.connect(func(): inherited.append(probe.color))
    for mode: String in ["dark","light"]:
        app.modules.options.set_theme_index(U.Palette.MODES.find(mode))
        var paper := U.background(U.PAPER)
        _check(shared == app.ui.screen.theme and changes == [paper],
            "Publish one complete %s theme change to the live screen, got %d" % [mode,changes.size()])
        await process_frame
        _check(inherited == [paper],
            "Deliver one %s theme change to the overlay child, got %d" % [mode,inherited.size()])
        changes.clear()
        inherited.clear()

    var light := panel.bg_color
    var button := U.secondary(root, "Refresh probe", Callable())
    var hover := button.get_theme_stylebox("hover") as U.Surface
    U._tint_button(button, &"hover")
    var tween: Tween = hover.transition.get_ref() if hover.transition else null
    if tween: tween.custom_step(U.seconds(.016))
    shared.set_block_signals(true)
    U.apply_theme("dark")
    _check(shared.is_blocking_signals() and changes.is_empty() and panel.bg_color != light,
        "Repaint a blocked theme without unblocking or notifying its listeners")
    _check(tween and not tween.is_valid() and not hover.transition and hover.bg_color == U._button_color("hover", U.FACE),
        "A refresh cancels a running tint and repaints the hover role instead of preserving an intermediate color")
    button.free()
    shared.set_block_signals(false)

    # A palette listener can install new paint while the outer refresh is still running.
    var repaints: Array[Color] = []
    U.watch_palette(probe,func():
        repaints.append(probe.color)
        if repaints.size() == 1:
            U.set_plugin_appearance("qa.theme", {}, {}, {"colors":{"shared":{"paper":"#345678"}}}))
    U.apply_theme("light")
    _check(repaints == [light,Color("345678")],"Refresh direct bindings on both passes")
    _check(changes == [Color("345678")],"Publish only the final plugin appearance")
    changes.clear()
    probe.color = PINK
    U.set_plugin_appearance("qa.theme", {}, {})
    _check(changes == [light] and probe.color == PINK,"Remove plugin paint without replacing a local override")
    shared.changed.disconnect(record)
    probe.free()


func _preview_switches(app) -> void:
    var row := U.row(app.ui.overlay)
    var preview := U.toggle(row,"Preview",false,Callable(),true)
    var other := U.toggle(row,"Other",false,Callable(),true)
    var idle := preview.get_theme_stylebox("hover") as U.Surface
    _check(idle != other.get_theme_stylebox("hover"),"A preview switch owns its hover animation")
    var target := idle.bg_color
    preview.mouse_entered.emit()
    U.set_toggle(preview,true)
    U.set_toggle(preview,false)
    _check(preview.get_theme_stylebox("hover") == idle and idle.bg_color == target and not idle.transition,
        "Reusing a switch face restores its final color even during a hover")
    preview.mouse_exited.emit()
    for mode: String in ["dark","light"]:
        U.apply_theme(mode)
        for on: bool in [true,false]:
            U.set_toggle(preview,on)
            var stock := U.toggle(row,"Preview",on,Callable())
            _check(preview.accessibility_name == stock.accessibility_name and preview.alignment == stock.alignment
                and preview.custom_minimum_size == stock.custom_minimum_size,
                "Restored switches keep the same name, alignment and size in " + mode)
            for state: String in BUTTON_INK:
                var key: StringName = BUTTON_INK[state]
                _check(preview.get_theme_color(key) == stock.get_theme_color(key) and
                    preview.get_theme_stylebox(state).bg_color == stock.get_theme_stylebox(state).bg_color,
                    "Restored %s switch colors match stock in %s, %s" % [preview.text,mode,state])
            stock.free()
    row.free()


func _save_patch(path: String, contents: String) -> bool:
    var file := FileAccess.open(path+".new",FileAccess.WRITE)
    if not file: return false
    file.store_string(contents)
    file.close()
    return DirAccess.rename_absolute(path+".new",path) == OK


func _await_paint(style: StyleBoxFlat, expected: Color) -> bool:
    var deadline := Time.get_ticks_msec()+6000
    while not style.bg_color.is_equal_approx(expected) and Time.get_ticks_msec() < deadline:
        await create_timer(.05,true,false,true).timeout
    return style.bg_color.is_equal_approx(expected)


func _metric_reload(app, patch: String, metrics: Dictionary) -> void:
    _check(metrics.size() == U.RULES.size(), "Every size has a documented fallback")
    for key: StringName in U.RULES:
        _check(metrics.get(key) == U.RULES[key][0], "Stock size for " + String(key))
    var sheet := U.sheet(app.ui.overlay)
    var body := U.col(sheet)
    var row := U.row(body)
    var scroll := U.scroll(body).get_v_scroll_bar()
    var track := scroll.get_theme_stylebox("scroll") as StyleBoxFlat
    var thumb := scroll.get_theme_stylebox("grabber") as StyleBoxFlat
    _check(track.bg_color.a == 0. and scroll.get_minimum_size().x + thumb.expand_margin_left +
        thumb.expand_margin_right == metrics.scroll_thumb, "Keep the stock scrollbar thin with a transparent track")
    var action := U.button(row, "Save", Callable(), U.PINE, U.WHITE, "check")
    var cancel := U.button(row, "Cancel", Callable(), U.CANCEL_FILL, U.ACTIVE_INK)
    var danger := U.button(row, "Discard", Callable(), U.DANGER_FILL, U.ACTIVE_INK)
    var large := U.button(row, "Long label ".repeat(12))
    var icon := U.round_btn(row, "close", "Close")
    var choice := U.button(row, "Rain")
    U.set_choice(choice, false)
    var shortcut := U.round_btn(row, "camera", "Camera")
    U.style_shortcut(shortcut, false)
    var badge := U.badge_button(row, "all_apps", "All apps", Callable(), U.COMPACT)
    for preset in [U.DENSE, U.COMPACT, U.TOOL]:
        var compact := U.secondary(row, "Open", Callable(), "", preset)
        _check(compact.get_theme_font_size("font_size") == U.px(U.SMALL),
            "Compact text actions share the toolbar size at " + str(preset))
    var toggle := U.toggle(row, "Sound", false, Callable())
    var dropdown := U.dropdown(row, "Island")
    dropdown.add_item("Bay")
    dropdown.add_item("Cove")
    dropdown.select(1)
    var face: StyleBoxFlat = action.get_theme_stylebox("normal")
    _check(face.border_width_top == metrics.line_button, "Use the stock button outline on an action")
    var close_face := icon.get_theme_stylebox("normal") as U.Surface
    _check(close_face.corner_radius_top_left >= U.px(U.ACTION) / 2.
        and is_equal_approx(close_face.anti_aliasing_size, U.Config.bundled_values().ui.paint.outline_smoothing_px)
        and close_face.shadow_offset.y == U.px(U.XXS) and U.px(close_face.bevel) == metrics.line_button_bevel
        and icon.get_theme_stylebox("pressed").shadow_size == 0,
        "Raise the round Close button at rest and flatten its shadow when pressed")
    _check(choice.get_theme_stylebox("normal").border_width_top == metrics.line_button_tile
        and shortcut.get_theme_stylebox("normal").border_width_top == metrics.line_button_tile,
        "Use the same stronger outline for choices and HUD shortcuts")
    _check(action.custom_minimum_size == Vector2.ONE * U.px(U.ACTION) and
        large.custom_maximum_size.x == U.px(U.LIMIT) and large.tooltip_text == large.text,
        "Bound standalone button extents and preserve the full label")
    _check(icon.accessibility_name == "Close" and toggle.text == "Off", "Name icon and two-state controls")
    U.set_toggle(toggle,true)
    _check(toggle.text == "On" and "Sound" in toggle.accessibility_name, "Announce the saved switch value")
    _check(_save_patch(patch, """[ui.metrics]
button_action = 1000
font_body = 20
space_md = 14
space_lg = 18
radius_control = 10
icon_default = 28
width_picker = 190
line_button = 3
line_button_tile = 4
line_button_bevel = 4
line_focus = 3
font_small = 16.5
scroll_thumb = 8
[ui.sizing]
font_scale = 1.2
control_scale = 1.25
spacing_scale = 0.75
corner_scale = 0.5
icon_scale = 0.75
[ui.paint]
outline_smoothing_px = 1.75
[ui.motion]
duration_scale = 0.0
[ui.palette.shared]
action_hover_blend = 0.5
action_bevel_blend = 0.6
"""), "Save a size and scale override")
    var deadline := Time.get_ticks_msec() + 6000
    while action.custom_minimum_size.y != 60 and Time.get_ticks_msec() < deadline:
        await create_timer(.05,true,false,true).timeout
    _check(action.custom_minimum_size == Vector2(60,60) and icon.custom_minimum_size == Vector2(60,60),
        "Clamp before scaling text and icon buttons")
    _check(action.get_theme_font_size("font_size") == 24 and action.get_theme_constant("icon_max_width") == 21,
        "Apply text and icon scales exactly once")
    for button: Button in [action, cancel, danger]:
        var normal := button.get_theme_stylebox("normal") as U.Surface
        var hover := button.get_theme_stylebox("hover") as U.Surface
        _check(hover.bg_color.is_equal_approx(normal.bg_color.lerp(U.background(U.KEYCAP), .5)),
            "Reload the shared hover blend for " + button.text)
        var lip := U.background(U.ACTIVE_LIP) if button == action else normal.bg_color.lerp(U.background(U.ACTIVE_INK), .6)
        _check(normal.bevel_color.is_equal_approx(lip), "Reload the action bevel for " + button.text)
    _check(row.get_theme_constant("separation") == 11 and face.content_margin_left == 14 and
        face.corner_radius_top_left == 5, "Update open row, padding and corners")
    for state in ["normal","hover","pressed","hover_pressed","disabled"]:
        _check(action.get_theme_stylebox(state).corner_radius_top_left == 5, "Keep the same shape in " + state)
        _check(action.get_theme_stylebox(state).border_width_top == 3 and
            toggle.get_theme_stylebox(state).border_width_top == 3 and
            dropdown.get_theme_stylebox(state).border_width_top == 3,
            "Update action, switch and picker together in " + state)
    _check(icon.get_theme_stylebox("hover").border_width_top == 3 and U.px(close_face.bevel) == 4
        and is_equal_approx(close_face.anti_aliasing_size, 1.75)
        and choice.get_theme_stylebox("normal").border_width_top == 4
        and shortcut.get_theme_stylebox("normal").border_width_top == 4,
        "Update open Close, choice and shortcut styles when the shared metrics reload")
    var ring := action.get_theme_stylebox("focus") as StyleBoxFlat
    _check(ring.border_width_top == 3 and ring.expand_margin_top == 6, "Keep one stroke clear around focus")
    _check(ring.corner_radius_top_left - ring.expand_margin_left == face.corner_radius_top_left,
        "The focus ring and the button keep the same corner center after scaling")
    _check(dropdown.custom_minimum_size.x == 238 and dropdown.selected == 1 and
        dropdown.get_popup().get_theme_font_size("font_size") == 19,
        "Retain popup selection and fall back on invalid fractional type size")
    _check(scroll.get_minimum_size().x + thumb.expand_margin_left + thumb.expand_margin_right == 10.,
        "Apply the scrollbar thickness and control scale once to an open scrollbar")
    var target := action.get_theme_stylebox("hover") as U.Surface
    var hover_color := target.bg_color
    action.mouse_entered.emit()
    U.set_toggle(toggle,false)
    _check(U.seconds(.12) == 0. and target.bg_color == hover_color and not target.transition
        and toggle.get_node("Thumb").get_meta("progress") == 0.,
        "Zero duration applies hover and switch changes immediately")
    action.mouse_exited.emit()
    DirAccess.remove_absolute(patch)
    deadline = Time.get_ticks_msec() + 6000
    while action.custom_minimum_size.y != metrics.button_action and Time.get_ticks_msec() < deadline:
        await create_timer(.05,true,false,true).timeout
    _check(face.corner_radius_top_left == metrics.radius_control, "Removing the patch restores live defaults")
    _check(_save_patch(patch, """[ui.metrics]
line_rule = 1
[ui.sizing]
icon_scale = 1.3
control_scale = 0.8
"""), "Save large artwork, small controls and the legacy outline")
    deadline = Time.get_ticks_msec() + 6000
    while badge.custom_minimum_size.x == metrics.button_compact and Time.get_ticks_msec() < deadline:
        await create_timer(.05,true,false,true).timeout
    var art := badge.get_theme_constant("icon_max_width")
    _check(art > 0 and art * sqrt(2.) <= badge.custom_minimum_size.x,
        "Keep all four artwork corners inside a compact circular button when icon scale grows")
    _check(close_face.border_width_top == 1 and shortcut.get_theme_stylebox("normal").border_width_top == 1,
        "A legacy line rule still styles actions and shortcut tiles")
    DirAccess.remove_absolute(patch)
    deadline = Time.get_ticks_msec() + 6000
    while badge.custom_minimum_size.x != metrics.button_compact and Time.get_ticks_msec() < deadline:
        await create_timer(.05,true,false,true).timeout
    sheet.queue_free()


func _accent_states(app, colors: Dictionary) -> void:
    var settings: Button = app.ui.settings_btn
    var loading := U.background(&"loading.progress")
    var blue_swatch := U.background(&"accent_picker.blue")
    for mode: String in ["light", "dark"]:
        U.apply_theme(mode,U.Palette.DEFAULT_ACCENT)
        if mode == "light":
            _check(U.background(&"slider_fill").is_equal_approx(Color("126456"))
                and U.background(&"slider_track").is_equal_approx(Color("ddcca4"))
                and U.background(&"slider_handle").is_equal_approx(Color("ffda68")),
                "Light Yellow pairs the original slider rails with a yellow handle")
            _check(U.background(U.HEADING_INK).is_equal_approx(Color("126456"))
                and U.background(&"settings.switch_on_hover").is_equal_approx(Color("187566")),
                "Light Yellow uses the original heading and enabled switch shades")
            _check(U.background(&"ribbon").is_equal_approx(Color("176857"))
                and U.background(&"ribbon_edge").is_equal_approx(Color("144a40")),
                "Light Yellow uses the original Settings ribbon shades")
        else:
            _check(U.background(U.PAPER).is_equal_approx(Color("182635")),
                "Dark Yellow uses the original blue-gray menu background")
            _check(U.background(U.FACE).is_equal_approx(Color("273d50"))
                and U.background(&"settings.switch_idle").is_equal_approx(Color("273d50")),
                "Dark Yellow uses the original blue-gray buttons and off switches")
            _check(U.background(&"button_hover_accent").is_equal_approx(Color("35536c"))
                and U.background(&"ribbon").is_equal_approx(Color("274760")),
                "Dark Yellow uses the original blue-gray hover and ribbon shades")
        var normal: StyleBoxFlat = settings.get_theme_stylebox("normal")
        var hover: StyleBoxFlat = settings.get_theme_stylebox("hover")
        var down: StyleBoxFlat = settings.get_theme_stylebox("pressed")
        var focused: StyleBoxFlat = settings.get_theme_stylebox("focus")
        var shades := {U.PAPER: [], U.FACE: [], U.HEADING_INK: [], &"ribbon": [], &"button_focus": []}
        for color: String in U.Palette.ACCENTS:
            U.apply_theme(mode,color)
            var label := "%s %s" % [mode,color]
            var key := "selection_accent_dark" if mode == "dark" else "selection_accent"
            var expected := Color(colors.get(color, {}).get(key, colors[key]))
            var fill := U.background(U.ACTIVE)
            _check(fill.is_equal_approx(expected) and U.background(&"settings.navigation") == fill,
                label + " uses the accent for both buttons and selected categories")
            for role: StringName in shades:
                var shade := U.color(role)
                _check(shade not in shades[role],label + " has its own " + String(role))
                shades[role].append(shade)
            _assert_contrast(U.foreground(U.ACTIVE_INK),fill,4.5,label + " selected control text")
            _assert_contrast(U.foreground(U.HEADING_INK),U.background(U.PAPER),4.5,label + " menu heading")
            _assert_contrast(U.foreground(U.KEYCAP),U.background(&"ribbon"),4.5,label + " Settings ribbon")
            _assert_contrast(U.foreground(U.SOFT),U.background(&"button_hover_accent"),4.5,label + " secondary text on hover")
            _check(U.background(&"loading.progress") == loading,"The loading art keeps its brand colors")
            _check(U.background(&"accent_picker.blue") == blue_swatch,"The Blue swatch shows its own color")

            var tint := U.color(&"button_down_modulate")
            var rest_light := normal.bg_color.srgb_to_linear().get_luminance()
            var hover_light := hover.bg_color.srgb_to_linear().get_luminance()
            var press_light := (down.bg_color * tint).srgb_to_linear().get_luminance()
            _check(press_light < hover_light and hover_light < rest_light if mode == "light"
                else press_light > hover_light and hover_light > rest_light,
                label + " HUD feedback increases in the same direction through hover and press")
            _check(hover.bg_color == U.background(&"hud.shortcut_hover")
                and down.bg_color == U.background(&"hud.shortcut_pressed")
                and settings.get_theme_stylebox("hover_pressed").bg_color == down.bg_color,
                label + " HUD Settings uses the accent interaction shades")
            _assert_contrast(focused.border_color,normal.bg_color,3.,label + " HUD Settings focus outline")
            _assert_contrast(U.foreground(U.INK),hover.bg_color,4.5,label + " HUD Settings hover text")
            _assert_contrast(U.foreground(U.INK) * tint,down.bg_color * tint,4.5,label + " HUD Settings pressed text")
    U.apply_theme("light",U.Palette.DEFAULT_ACCENT)


func _variable_reload(app, patch: String) -> void:
    var first := U.button(app.ui.overlay,"Shared A",Callable(),U.PAPER)
    var second := U.button(app.ui.overlay,"Shared B",Callable(),U.MINT)
    var literal := U.button(app.ui.overlay,"Literal",Callable(),U.SEA)
    var a: StyleBoxFlat = first.get_theme_stylebox("normal")
    var b: StyleBoxFlat = second.get_theme_stylebox("normal")
    var c: StyleBoxFlat = literal.get_theme_stylebox("normal")
    var normal := a.bg_color
    var contents := """[ui.colors]
qa_shared = "#ff1493"
[ui.colors.dark]
qa_shared = "#77bf41"
[ui.palette.light]
paper = "$qa_shared"
mint = "$qa_shared"
sea = "#ffcc71"
[ui.palette.dark]
paper = "$qa_shared"
mint = "$qa_shared"
sea = "#ffcc71"
"""
    _check(_save_patch(patch,contents),"Save two roles that reference one variable")
    _check(await _await_paint(a,PINK) and _pink(b.bg_color),"One variable reaches both existing buttons")
    _check(c.bg_color.is_equal_approx(Color("ffcc71")),"A literal hex value still reaches its control")
    app.db.settings.accent_color = "blue"
    U.apply_theme("light","blue")
    var probe := U.button(app.ui.overlay,"Accent probe",Callable(),U.ACTIVE,U.ACTIVE_INK)
    var face: StyleBoxFlat = probe.get_theme_stylebox("normal")
    var blue := face.bg_color
    var override := contents.replace('[ui.colors]\n','[ui.colors]\nselection_accent = "#aabbcc"\n')
    _check(_save_patch(patch,override),"Save a shared color override with Blue selected")
    _check(await _await_paint(face,Color("aabbcc")),"A shared local color overrides Blue")
    _check(_save_patch(patch,contents),"Remove the shared color override")
    _check(await _await_paint(face,blue),"Removing the local override restores Blue")
    probe.queue_free()
    app.db.settings.erase("accent_color")
    U.apply_theme("light",U.Palette.DEFAULT_ACCENT)
    _check(_save_patch(patch,contents.replace("#ff1493","#705af0")),"Save a change to just the shared variable")
    _check(await _await_paint(a,Color("705af0")) and b.bg_color.is_equal_approx(Color("705af0")),
        "Changing the variable alone repaints both controls")
    _check(c.bg_color.is_equal_approx(Color("ffcc71")),"The literal stays independent of the variable")
    app.db.settings.app_theme = "dark"
    U.apply_theme("dark")
    _check(a.bg_color.is_equal_approx(Color("77bf41")) and b.bg_color.is_equal_approx(Color("77bf41")),
        "The dark variable overrides the same shared name in both roles")
    app.db.settings.app_theme = "light"
    U.apply_theme("light")
    _check(_save_patch(patch,'[ui.colors]\ncream = "#a6b9c8"\n[ui.palette.light]\nmint = "$cream"\n'),
        "Save a local patch written with an older variable name")
    _check(await _await_paint(a,Color("a6b9c8")) and b.bg_color == Color("a6b9c8"),
        "An old variable name still controls both current roles and older references")
    _check(_save_patch(patch,'[ui.palette.light]\npaper = "$missing_qa_variable"\n'),"Save an unknown reference")
    _check(await _await_paint(a,normal),"An unknown reference restores the bundled role color")
    DirAccess.remove_absolute(patch)
    first.queue_free()
    second.queue_free()
    literal.queue_free()


func _color_roles(values: Dictionary, table: String, group: String,
        steps: PackedStringArray, pink_variables: Dictionary) -> void:
    var current := PackedStringArray(["["+table+"]"])
    for key: String in values:
        var value: Variant = values[key]
        if value is Dictionary:
            _color_roles(value,table+"."+key,group+key+".",steps,pink_variables)
        elif value is String:
            var original: Variant = Config.resolve_color(value,U.Palette.variable_tables(),false,true)
            if not original is Color:
                _check(false,"Resolve a valid color for "+table+"."+key)
                continue
            var marker := Color(PINK,original.a)
            var reference := group+key
            _check(U.color(reference).is_equal_approx(original),"Resolve "+table+"."+key)
            var encoded := "#"+marker.to_html()
            # Mirror a reload without notifying every control for every individual role.
            var stock := Config._sections
            var edited := stock.duplicate()
            edited[table] = stock.get(table, {}).duplicate()
            edited[table][key] = encoded
            Config._replace_sections(edited, Config._local_sections)
            _check(U.color(reference).is_equal_approx(marker),"Change "+table+"."+key+" individually")
            Config._replace_sections(stock, Config._local_sections)
            _check(U.color(reference).is_equal_approx(original),"Restore "+table+"."+key+" individually")
            var name := "palette_test_"+encoded.right(2)
            pink_variables[name] = encoded
            current.append('%s = "$%s"' % [key,name])
            _role_checks += 1
    if current.size() > 1: steps.append_array(current)


func _audit_controls(top: Control, label: String) -> void:
    for control: Control in top.find_children("*","Control",true,false):
        if not control.is_visible_in_tree(): continue
        if control is ColorRect and control.material == null:
            _inspect(control.color,label+" "+str(control.name)+" fill")
        if control is Label or control is BaseButton or control is LineEdit or control is TextEdit:
            for color in BUTTON_INK.values():
                if control.has_theme_color(color): _inspect(control.get_theme_color(color),label+" "+str(control.name)+" "+color)
        elif control is RichTextLabel and control.has_theme_color(&"default_color"):
            _inspect(control.get_theme_color(&"default_color"),label+" "+str(control.name)+" text")
        var states: Array[String] = []
        if control is BaseButton: states.assign(BUTTON_INK.keys())
        elif control is Panel or control is PanelContainer: states.assign(["panel"])
        elif control is LineEdit or control is TextEdit: states.assign(["normal","read_only","focus"])
        elif control is Range: states.assign(["fill","background","slider","grabber_area","grabber_area_highlight"])
        for state in states:
            if not control.has_theme_stylebox(state): continue
            var box := control.get_theme_stylebox(state)
            if box is StyleBoxFlat:
                if box.draw_center: _inspect(box.bg_color,label+" "+str(control.name)+" "+state+" fill")
                if [SIDE_LEFT,SIDE_TOP,SIDE_RIGHT,SIDE_BOTTOM].any(func(side): return box.get_border_width(side) > 0):
                    _inspect(box.border_color,label+" "+str(control.name)+" "+state+" edge")
                if box.shadow_size > 0: _inspect(box.shadow_color,label+" "+str(control.name)+" "+state+" shadow")


func _audit_stock(app, folder: String) -> void:
    for mode: String in ["light","dark"]:
        app.modules.options.set_theme_index(U.Palette.MODES.find(mode))
        await _button_feedback(mode)
        var client := U.background(&"desktop.window_status_surface")
        for role: StringName in [&"desktop.window_status_text", &"desktop.window_status_detail"]:
            _assert_contrast(U.foreground(role),client,4.5,"%s %s" % [mode,role])
        _assert_contrast(U.color(&"desktop.window_status_accent"),U.color(&"desktop.window_status_track"),3.,
            "%s app launch progress against its track" % mode)
        for ribbon: StringName in [U.RIBBON, &"desktop.dock_office"]:
            for state in ["normal","hover","pressed"]:
                _assert_contrast(U.foreground(U.KEYCAP), U._button_color(state,ribbon), 4.5,
                    "%s %s location label on %s" % [mode,state,ribbon])
        var previous := _contrast_checks
        for page: String in [""] + PAGES:
            if page and not _open_page(app,page): continue
            await process_frame
            _check(app.mode == page,"Open %s for the %s contrast audit" % [page,mode])
            for control: Control in app.ui.find_children("*","Control",true,false):
                if control.is_visible_in_tree(): _contrast_control(control,mode+"/"+page)
            if page == "settings":
                var view = app.modules.options._settings
                for category: String in view.CATEGORIES:
                    if category == "environment": continue
                    view.select(category)
                    await process_frame
                    for c: Control in app.ui.overlay.find_children("*","Control",true,false):
                        if c.is_visible_in_tree(): _contrast_control(c,mode+"/settings/"+category)
            if page:
                app.close_all()
                await process_frame
        _check(_contrast_checks-previous > 1000,"Audit rendered control states in " + mode)
        await _reported_controls(app,mode,folder)


func _pointer(view: Viewport, point: Vector2, held := false, click := false) -> void:
    var event: InputEventMouse = InputEventMouseButton.new() if click else InputEventMouseMotion.new()
    if click:
        event.button_index = MOUSE_BUTTON_LEFT
        event.pressed = held
    event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
    event.position = point
    event.global_position = point
    view.push_input(event,true)


func _button_feedback(mode: String) -> void:
    # A dedicated viewport exercises real pointer capture without activating
    # the island HUD. Step tweens directly so the checks work at any frame rate.
    var view := SubViewport.new()
    view.size = Vector2i(1000,300)
    root.add_child(view)
    view.notify_mouse_entered()
    var sheet := U.fill(U.sheet(view))
    sheet.theme = U.theme()
    var body := U.col(sheet)
    var actions := U.row(body)
    var primary := U.primary(actions,"Save",Callable(),"check")
    var secondary := U.secondary(actions,"Details",Callable(),"list")
    var cancel := U.cancel(actions,"Keep",Callable(),"back")
    var danger := U.danger(actions,"Remove",Callable(),"trash")
    var quiet := U.button(actions,"Quiet",Callable(),U.CLEAR)
    var row := U.row(body)
    var category := U.category(row,"Display","desktop",Callable())
    U.set_category(category,true)
    var choice := U.round_btn(row,"grid","Grid view",Callable(),U.TOOL)
    U.set_choice(choice,true,false)
    _check(choice.accessibility_name == "Grid view, selected","Keep the name of a selected icon choice")
    U.set_choice(choice,false,false)
    _check(choice.accessibility_name == "Grid view","Restore the icon choice name on deselection")
    var toggle := U.toggle(row,"Labels",true,Callable())
    var picker := U.dropdown(row,"Area")
    picker.add_item("Island")
    await process_frame
    await process_frame

    var roles := {primary:U.ACTIVE,secondary:U.FACE,cancel:U.CANCEL_FILL,danger:U.DANGER_FILL}
    for c: Button in roles:
        _check(c.get_theme_stylebox("normal").bg_color == U.background(roles[c])
            and c.size.y == U.px(U.ACTION),"%s %s uses the requested action and size" % [mode,c.text])
    for c: Button in [primary,secondary,cancel,danger,quiet,category,choice,toggle,picker]:
        var bounds := c.get_global_rect()
        var rest := c.get_theme_stylebox("normal") as U.Surface
        var hover := c.get_theme_stylebox("hover") as U.Surface
        var origin := rest.bg_color
        var target := hover.bg_color
        var label := mode + " " + (c.text if c.text else c.accessibility_name)
        _check(target != rest.bg_color and target != c.get_theme_stylebox("pressed").bg_color,
            label + " distinguishes hover and press")
        if c.icon:
            for state: String in BUTTON_INK:
                _check(c.get_theme_color("icon_"+state+"_color") == c.get_theme_color(BUTTON_INK[state]),
                    label + " keeps symbol and label ink together in " + state)
        if c == category or c == toggle:
            _assert_contrast(c.get_theme_color("font_hover_color"),target,4.5,label+" hover")
        c.grab_focus()
        var ring := c.get_theme_stylebox("focus") as U.Surface
        _check(c.has_focus(true) and not ring.draw_center and ring.border_width_top > 0,label+" keeps a focus ring")
        _pointer(view,bounds.get_center())
        var tween: Tween = hover.transition.get_ref() if hover.transition else null
        _check(c.is_hovered() and tween and hover.bg_color == rest.bg_color,label+" enters from rest")
        if not tween: continue
        tween.custom_step(U.seconds(.016))
        var midway := hover.bg_color
        _check(midway != target and midway != rest.bg_color,label+" animates the face")
        _pointer(view,Vector2.ONE)
        _check(rest.bg_color == midway and hover.bg_color == target and c.get_global_rect() == bounds,
            label+" reverses from the current paint without moving the hit target")
        var release: Tween = rest.transition.get_ref() if rest.transition else null
        if release: release.custom_step(U.seconds(.12))
        _check(release and rest.bg_color == origin,label+" returns to the palette role in 120 ms")

    var inside := primary.get_global_rect().get_center()
    var pressed := primary.get_theme_stylebox("pressed") as U.Surface
    var down_color := pressed.bg_color
    _pointer(view,inside)
    _pointer(view,inside,true,true)
    _check(primary.button_pressed and primary.self_modulate == U.color(&"button_down_modulate"),
        "A press tints the action immediately")
    var press_tween: Tween = pressed.transition.get_ref() if pressed.transition else null
    if press_tween: press_tween.custom_step(U.seconds(.07))
    _check(press_tween and pressed.bg_color == down_color,"A press settles on its palette role in 70 ms")
    _pointer(view,Vector2.ONE,true)
    _check(primary.self_modulate == U.color(&"button_up_modulate"),"Dragging outside cancels the tint")
    _pointer(view,inside,true)
    _check(primary.self_modulate == U.color(&"button_down_modulate"),"Dragging back resumes the tint")
    _pointer(view,inside,false,true)
    _check(primary.self_modulate == U.color(&"button_up_modulate"),"Release restores the button tint")
    primary.disabled = true
    _pointer(view,Vector2.ONE)
    _pointer(view,inside)
    _pointer(view,inside,true,true)
    _pointer(view,Vector2.ONE,true)
    _pointer(view,inside,true)
    _pointer(view,inside,false,true)
    _check(primary.get_draw_mode() == BaseButton.DRAW_DISABLED
        and primary.self_modulate == U.color(&"button_up_modulate"),
        "Dragging across a disabled action cannot leave a press tint")
    var reduced := U.reduced_motion
    U.reduced_motion = true
    _pointer(view,quiet.get_global_rect().get_center())
    _check(quiet.get_theme_stylebox("hover").bg_color == U.background(&"button_hover_transparent"),
        "Reduced motion shows the hover role immediately")
    U.reduced_motion = reduced
    view.queue_free()


func _open_page(app, page: String) -> bool:
    if page in WORKSPACE_PAGES and not app.feeds.nested: return false
    if page in ["tailscale", "system_panel"] and not app.pages.has(page): return false
    app.open(page, PAGE_ARGS.get(page,{}))
    return true


func _contrast_control(control: Control, context: String) -> void:
    if control is Button and control.text:
        for state in BUTTON_INK:
            if control.disabled != (state == "disabled"): continue
            _sample(control,control.text,BUTTON_INK[state],state,context)
    elif control is Label and control.text:
        _sample(control,control.text,&"font_color","normal",context)
        var parent := control.get_parent()
        while parent is Control and not parent is BaseButton: parent = parent.get_parent()
        if parent is BaseButton and not parent.disabled:
            for state in ["hover","pressed","hover_pressed"]:
                _sample(control,control.text,&"font_color",state,context)
    elif control is RichTextLabel and control.get_parsed_text():
        _sample(control,control.get_parsed_text(),&"default_color","normal",context)
    elif control is LineEdit or control is TextEdit:
        var words: String = control.text if control.text else control.placeholder_text
        var ink := &"font_placeholder_color" if control.text.is_empty() else &"font_color"
        if words: _sample(control,words,ink,"normal" if control.editable else "read_only",context)


func _sample(control: Control, words: String, ink: StringName, state: String, context: String) -> void:
    var behind := _surface(control,state)
    if behind.a < .99: return
    var foreground := control.get_theme_color(ink)
    if control is Label and control.label_settings: foreground = control.label_settings.font_color
    _assert_contrast(foreground,behind,3. if state == "disabled" else 4.5,
        "%s · %s · %s" % [context,words.replace("\n"," ").left(65),state])


func _surface(control: Control, state: String) -> Color:
    var composite := Color(0,0,0,0)
    var node: Node = control
    while node:
        var style := ""
        if node is PanelContainer or node is Panel: style = "panel"
        elif node is Button: style = "disabled" if node.disabled else ("normal" if state == "focus" else state)
        elif node is LineEdit or node is TextEdit: style = "normal" if node.editable else "read_only"
        if style and node.has_theme_stylebox(style):
            var box: StyleBox = node.get_theme_stylebox(style)
            if box is StyleBoxFlat and box.draw_center: composite = box.bg_color.blend(composite)
        elif node is ColorRect: composite = node.color.blend(composite)
        if composite.a >= .99: break
        node = node.get_parent()
    return composite


func _assert_contrast(ink: Color, surface: Color, minimum: float, label: String) -> void:
    var a := surface.blend(ink).srgb_to_linear().get_luminance()
    var b := surface.srgb_to_linear().get_luminance()
    var ratio := (maxf(a,b)+.05)/(minf(a,b)+.05)
    _contrast_checks += 1
    _check(ratio >= minimum,"%s has %.2f to 1 contrast, need %.1f (#%s on #%s)" %
        [label,ratio,minimum,ink.to_html(),surface.to_html()])


func _reported_controls(app, mode: String, folder: String) -> void:
    var edge := U.color(U.CARD_OUTLINE)
    _assert_contrast(edge, U.background(U.PAPER), 3., mode + " card against paper")
    for fill in [U.WHITE, U.FACE]:
        var tile := U.plate(fill, U.R_CONTROL)
        var label := "%s %s card" % [mode, fill]
        _check(tile.border_width_top == U.px(U.FOCUS) and tile.border_color == edge, label + " uses the shared outline")
        _assert_contrast(edge, tile.bg_color, 3., label + " against its fill")
    var selected := U.plate(U.WHITE, U.R_CARD, 0, 0, 0, U.ACTIVE_OUTLINE, U.SELECT)
    _check(selected.border_width_top == U.px(U.SELECT) and selected.border_color == U.color(U.ACTIVE_OUTLINE),
        "Explicit selection styling takes priority over the card outline")
    var resize: Dictionary = app.db.pocket_resize(10)
    if not resize.is_empty(): _check(not app.db.change(resize),"Open all ten pocket slots")
    var pockets: Array = app.db.pocket_bar()
    _check(pockets.size() == 10 and pockets.has(""),"Audit both occupied and empty slots")
    var occupied := pockets.find_custom(func(id): return not id.is_empty())
    if occupied >= 0: app.equip(pockets[occupied])
    var states := ["normal","hover","pressed","hover_pressed"]
    for index in pockets.size():
        var button: Button = app.ui.quick_slot(index)
        var rest: StyleBoxFlat = button.get_theme_stylebox("normal")
        var hover: StyleBoxFlat = button.get_theme_stylebox("hover")
        var pressed: StyleBoxFlat = button.get_theme_stylebox("pressed")
        var focus: StyleBoxFlat = button.get_theme_stylebox("focus")
        _check(rest.bg_color != hover.bg_color and hover.bg_color != pressed.bg_color and not focus.draw_center,
            "%s slot %d distinguishes hover, press and focus" % [mode,index+1])
        _assert_contrast(focus.border_color,hover.bg_color,3.,"%s pocket focus outline" % mode)
        var keycap: PanelContainer = button.get_node("Hotkey")
        var key: Label = keycap.get_child(0)
        var key_style: StyleBoxFlat = keycap.get_theme_stylebox("panel")
        _check(key.get_theme_font_size("font_size") == U.px(U.SMALL), "%s pocket shortcut label size" % mode)
        _assert_contrast(key.get_theme_color("font_color"),key_style.bg_color,4.5,"%s pocket shortcut" % mode)
        if pockets[index].is_empty():
            var mark: TextureRect = button.get_child(0)
            _check(mark.texture == U.glyph_texture("plus",&"hud.quickbar_icon"),"Use the pocket foreground for Add")
            for state in states:
                var fill: Color = button.get_theme_stylebox(state).bg_color
                _assert_contrast(U.foreground(&"hud.quickbar_icon"),fill,4.5,"%s empty pocket %s" % [mode,state])
    if occupied >= 0: app.equip(pockets[occupied])
    var worker := Worker.new()
    worker.live = "question"
    worker.action = "question"
    worker.seeking = true
    worker.confirmation = {"request":"palette-review","native":true}
    var tag := WorkerTag.new()
    tag.setup(app.ui.screen,"Palette",func(_visitor: String): pass)
    tag.refresh(worker,"Pip","Ferry timetable",true)
    tag.position = Vector2(290,110)
    tag.show()
    _check(tag._action.text == "Review permission" and tag._action.get_index() < tag._title.get_index(),
        "The permission action appears before the chat title")
    for state in states:
        var box: StyleBoxFlat = tag.get_theme_stylebox(state)
        for line in [tag._title,tag._action]:
            _assert_contrast(line.get_theme_color("font_color"),box.bg_color,4.5,"%s request %s" % [mode,state])
        _assert_contrast(box.border_color,box.bg_color,3.,"%s request outline %s" % [mode,state])
    var kit := FieldKit.new()
    for face in [[kit.approve,&"worker_tag.decision_symbol"],[kit.decline,&"worker_tag.decision_symbol"],[kit.review,U.GOLD_INK]]:
        var material: StandardMaterial3D = face[0].get_node("Face").material_override
        _assert_contrast(U.foreground(face[1]),material.albedo_color,4.5,"%s %s key" % [mode,face[0].name])
    kit.free()
    if DisplayServer.get_name() != "headless" and "--capture-themes" in OS.get_cmdline_user_args():
        var motion := InputEventMouseMotion.new()
        var empty := pockets.find("")
        motion.position = app.ui.quick_slot(empty).get_global_rect().get_center()
        motion.global_position = motion.position
        root.push_input(motion,true)
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(folder.path_join("pockets-and-request-"+mode+".png"))
    tag.queue_free()


func _inspect(value: Color, label: String) -> void:
    if value.a < .01: return
    _visible_checks += 1
    _check(_pink(value),"Audit "+label+" ("+value.to_html()+")")


func _pink(value: Color) -> bool:
    return absf(value.r-PINK.r) < .025 and absf(value.g-PINK.g) < .025 and absf(value.b-PINK.b) < .025


func _pink_pixels(image: Image, area: Rect2i) -> int:
    var count := 0
    for y in range(area.position.y,area.end.y,4):
        for x in range(area.position.x,area.end.x,4):
            var value := image.get_pixel(x,y)
            if value.a > .6 and _pink(value): count += 1
    return count


func _check(ok: bool, description: String) -> void:
    if ok: return
    _failures += 1
    printerr("FAIL ",description)
