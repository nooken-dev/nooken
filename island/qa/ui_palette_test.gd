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
    var app := App.new()
    app.qa_path = folder.path_join("save")
    app.game_config = Config.new()
    app.game_config.paths = [Config.MASTER,patch]
    root.add_child(app)
    await app.started
    var parser: RefCounted = ClassDB.instantiate("GameConfigParser")
    var parsed: Dictionary = parser.parse(FileAccess.get_file_as_string(Config.MASTER))
    if not parsed.has("values"):
        printerr("FAIL Parse the complete master palette")
        quit(1)
        return
    var modes: Dictionary = parsed.values.ui.palette
    var steps := PackedStringArray()
    for mode: String in ["light","dark"]:
        U.Palette.apply(mode)
        _color_roles(modes[mode],"ui.palette."+mode,"",steps)
    U.apply_theme("light")

    var button := U.button(app.ui.overlay,"Palette probe")
    const PHONE_BADGE := "res://badges/phone.svg"
    var badge: Texture2D = U.badge_texture(PHONE_BADGE)
    var hover: StyleBoxFlat = button.get_theme_stylebox("hover")
    _check(not _pink(hover.bg_color),"The stock button hover is distinct from the test color")
    var edits := "\n".join(steps)
    var file := FileAccess.open(patch+".new",FileAccess.WRITE)
    file.store_string(edits)
    file.close()
    _check(DirAccess.rename_absolute(patch+".new",patch) == OK,"Save the complete test palette")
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


func _color_roles(values: Dictionary, table: String, group: String, steps: PackedStringArray) -> void:
    var current := PackedStringArray(["["+table+"]"])
    for key: String in values:
        var value: Variant = values[key]
        if value is Dictionary:
            _color_roles(value,table+"."+key,group+key+".",steps)
        elif value is String and Color.html_is_valid(value):
            var original := Color.html(value)
            var marker := Color(PINK,original.a)
            var reference := group+key
            _check(U.color(reference).is_equal_approx(original),"Resolve "+table+"."+key)
            var encoded := "#"+marker.to_html()
            Config._sections[table][key] = encoded
            _check(U.color(reference).is_equal_approx(marker),"Change "+table+"."+key+" individually")
            Config._sections[table][key] = value
            current.append('%s = "%s"' % [key,encoded])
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
