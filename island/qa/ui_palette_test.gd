extends SceneTree
## Exercise every TOML color individually, then save a pink palette into a running island.
const App := preload("res://core/island.gd")
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const PINK := Color("ff1493")
const PAGES := [
    "phone", "settings", "hud_shortcuts", "hud_animation", "help", "watch", "camera", "style",
    "bag", "build", "islands", "region_form", "projects", "quick_find", "organize", "archive", "devices",
    "postcards", "keypad", "patterns", "board", "drawer", "models", "tuner"
]

var _failures := 0
var _role_checks := 0
var _visible_checks := 0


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
    var defaults := Config.bundled_values()
    if not defaults.get("ui",{}).has("palette"):
        printerr("FAIL Parse the complete palette from bundled fragments")
        quit(1)
        return
    _check(Config.color_value("ui.colors","primary") is Color,"Load the palette fragment at startup")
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

    var button := U.button(app.ui.overlay,"Palette probe")
    const PHONE_BADGE := "res://badges/phone.svg"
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
            app.open(page)
            await process_frame
            _check(app.mode == page and U.Palette.dark == (mode == "dark"),"Navigate to %s in %s appearance" % [page,mode])
            _audit_controls(app.ui.overlay if page != "build" else app.ui.action,page+" "+mode)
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
    print("UI PALETTE %d individual colors, %d visible paint checks, %d failures" % [_role_checks,_visible_checks,_failures])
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
            for color in [&"font_color",&"font_hover_color",&"font_pressed_color",&"font_focus_color",&"font_disabled_color"]:
                if control.has_theme_color(color): _inspect(control.get_theme_color(color),label+" "+str(control.name)+" "+color)
        elif control is RichTextLabel and control.has_theme_color(&"default_color"):
            _inspect(control.get_theme_color(&"default_color"),label+" "+str(control.name)+" text")
        var states: Array[String] = []
        if control is BaseButton: states.assign(["normal","hover","pressed","disabled","hover_pressed"])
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
