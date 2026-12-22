extends SceneTree
## Exercise every TOML color individually, then save a pink palette into a running island.
const App := preload("res://runtime/island.gd")
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const Worker := preload("res://world/worker_walk.gd")
const WorkerTag := preload("res://ui/worker_tag.gd")
const FieldKit := preload("res://world/people/field_kit.gd")
const PINK := Color("ff1493")
const PAGES := [
    "phone", "settings", "stock_settings", "plugins", "plugin_content", "hud_shortcuts", "hud_animation", "help", "watch", "tailscale", "camera", "style",
    "bag", "build", "islands", "region_form", "projects", "quick_find", "organize", "archive", "devices",
    "album", "keypad", "board", "drawer", "models", "tuner", "confirm_quit", "connections",
    "app_library", "window_settings", "dock_settings", "system_panel", "sound_detail", "home_assistant", "home_disconnect",
    "corner_form", "corner_settings", "corner_desks", "corner_preset", "corner_sites", "codex", "chats", "codex_tasks"
]
const WORKSPACE_PAGES := ["app_library","window_settings","dock_settings","corner_settings","corner_desks","corner_preset"]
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
    OS.set_environment("PUFFIN_GAME_CONFIG_SOURCE",Config.MASTER)
    OS.set_environment("PUFFIN_GAME_CONFIG",patch)
    var app := App.new()
    app.qa_path = folder.path_join("save")
    root.add_child(app)
    await app.started
    for id in ["puffin.phone", "puffin.work_corners", "puffin.tailscale", "puffin.home_assistant"]:
        if app.plugins.list_plugins().any(func(entry): return entry.id == id):
            _check(app.plugins.set_enabled(id,true).is_empty(),"Enable " + id + " for palette coverage")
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
    await _audit_stock(app,folder)
    var modes: Dictionary = defaults.ui.palette
    var variables: Dictionary = defaults.ui.colors
    var pink_variables := {}
    var steps := PackedStringArray()
    for mode: String in ["light","dark"]:
        U.Palette.apply(mode)
        var roles: Dictionary = modes.shared.duplicate(true)
        Config._merge_tables(roles,modes[mode])
        var colors := variables.duplicate()
        colors.merge(variables.get(mode,{}),true)
        _color_roles(roles,colors,"ui.palette."+mode,"",steps,pink_variables)
    app.db.settings.app_theme = "light"
    U.apply_theme("light")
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
            if page == "phone":
                var close := app.ui.overlay.find_child("PhoneClose",true,false) as Button
                _check(close != null and close.icon == U.glyph_texture("close",U.INK),"Phone uses the same ink close symbol as other menus")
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


func _color_roles(values: Dictionary, variables: Dictionary, table: String, group: String,
        steps: PackedStringArray, pink_variables: Dictionary) -> void:
    var current := PackedStringArray(["["+table+"]"])
    for key: String in values:
        var value: Variant = values[key]
        if value is Dictionary:
            _color_roles(value,variables,table+"."+key,group+key+".",steps,pink_variables)
        elif value is String:
            var hex: Variant = variables.get(value.substr(1)) if value.begins_with("$") else value
            if not (hex is String and Color.html_is_valid(hex)):
                _check(false,"Resolve a valid color for "+table+"."+key)
                continue
            var original := Color.html(hex)
            var marker := Color(PINK,original.a)
            var reference := group+key
            _check(U.color(reference).is_equal_approx(original),"Resolve "+table+"."+key)
            var encoded := "#"+marker.to_html()
            var entries: Dictionary = Config._sections.get_or_add(table,{})
            var old: Variant = entries.get(key)
            entries[key] = encoded
            _check(U.color(reference).is_equal_approx(marker),"Change "+table+"."+key+" individually")
            if old == null: entries.erase(key)
            else: entries[key] = old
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
        var client := U.background(&"desktop.window_status_surface")
        for role: StringName in [&"desktop.window_status_text", &"desktop.window_status_detail"]:
            _assert_contrast(U.foreground(role),client,4.5,"%s %s" % [mode,role])
        _assert_contrast(U.color(&"desktop.window_status_accent"),U.color(&"desktop.window_status_track"),3.,
            "%s app launch progress against its track" % mode)
        for ribbon: StringName in [U.RIBBON, &"desktop.dock_office"]:
            for state in ["normal","hover","pressed"]:
                _assert_contrast(U.foreground(U.KEYCAP), U._button_color(state,ribbon), 4.5,
                    "%s %s location label on %s" % [mode,state,ribbon])
        var table_surface := U.background(&"table.ribbon")
        _assert_contrast(U.foreground(U.PINE), table_surface, 4.5, mode + " table formula hint")
        _assert_contrast(U.foreground(U.SOFT), table_surface, 4.5, mode + " table keyboard hints")
        _assert_contrast(U.foreground(U.PINE), U.background(&"table.soft"), 4.5, mode + " table format badge")
        var previous := _contrast_checks
        for page: String in [""] + PAGES:
            if page and not _open_page(app,page): continue
            await process_frame
            if page == "home_assistant":
                var home = app.plugins.plugin("puffin.home_assistant")
                var deadline := Time.get_ticks_msec() + 2500
                while not home.checked and Time.get_ticks_msec() < deadline:
                    await process_frame
                _check(home.checked,"Render the device setup form")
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


func _open_page(app, page: String) -> bool:
    if page in WORKSPACE_PAGES and not app.feeds.nested: return false
    if page == "tailscale" and not app.pages.has(page): return false
    app.open(page,{"key":app.db.active} if page.begins_with("corner_") else {})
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
    for fill in [U.WHITE, U.FACE, &"plugins.puffin.snapmaker.cream", &"plugins.puffin.snapmaker.white"]:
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
