extends RefCounted
## One separately lit player in a transparent 3D viewport. Edits stay local
## until Wear it is pressed. The island actor keeps its pose and attachments.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
const Actor = preload("res://people/actor.gd")
const PALETTES = preload("res://people/palettes.gd").SWATCHES
const NAMES := {
    "outfit": Actor.STYLE_NAMES, "hat": Actor.HAT_NAMES,
    "hair": Actor.HAIR_NAMES, "skin": Actor.SKIN_NAMES
}
const TAGS := {"outfit": "Outfit", "hat": "Headwear", "hair": "Hair", "skin": "Skin tone"}
const CARD_BG := Color("d7efdf")

var app
var draft := {}
var model: Actor
var view: Camera3D
var _buttons := {}
var _labels := {}
var _textures := {}
var _turn := 0.
var _pose := 0.
var _zoom := false
var _zoom_button: Button
var _visor_button: Button
var _watch_button: Button
var _glance := 0.


func draw(controller, parent: Control) -> void:
    app = controller
    _labels.clear()
    _buttons.clear()
    if not app.args.has("look"):
        var initial := {}
        for key in NAMES:
            initial[key] = posmod(int(Config.preferred(app.db.settings,"preferences.appearance",key,0)), NAMES[key].size())
        app.args.look = initial
    draft = app.args.look
    if not draft.has("watch"): draft.watch = app.modules.watch.worn
    if not draft.has("visor"): draft.visor = app.stage.player.visor_equipped
    var body := U.row(parent, 16)
    U.stretch(body, true)
    _portrait(body)
    var paper := U.sheet(body, U.WHITE, 24, 19, 15, 0)
    U.stretch(paper, true)
    var sections := U.col(paper, 9)
    for key in NAMES:
        var group := U.col(sections, 5)
        group.size_flags_vertical = U.H
        var title := U.row(group, 5)
        U.txt(title, TAGS[key], 19, U.DARK, 920)
        U.gap(title)
        _labels[key] = U.txt(title, "", 16, U.PINE, 840)
        var row := U.row(group, 8)
        _buttons[key] = []
        for index in NAMES[key].size():
            var button := _sample(row, key, index)
            _buttons[key].append(button)
    var bottom := U.row(parent, 10)
    var reset := U.button(bottom, "Match outfit", _match, U.FOG, U.INK, "undo")
    reset.tooltip_text = "Use this outfit’s original hat, hair and skin tone"
    reset.name = "Match"
    _visor_button = U.button(bottom, "VR headset", _try_visor, U.FOG, U.INK, app.ui.badge("visor"))
    _visor_button.name = "PreviewVisor"
    _watch_button = U.button(bottom, "Watch", _try_watch, U.FOG, U.INK, app.ui.badge("watch"))
    _watch_button.name = "PreviewWatch"
    for button in [_visor_button, _watch_button]:
        button.toggle_mode = true
        button.add_theme_color_override("font_hover_pressed_color", U.INK)
        button.add_theme_stylebox_override("pressed", U.plate(U.MINT,17,17,0,0,U.PINE,2))
        button.add_theme_stylebox_override("hover_pressed", U.plate(U.SEA,17,17,0,0,U.PINE,2))
    U.gap(bottom)
    U.button(bottom, "Cancel", app.back, U.CLEAR, U.INK).name = "DiscardLook"
    U.button(bottom, "Wear it", _apply, U.PINE, U.WHITE, "check", 49, 24, 19).name = "Wear"
    _refresh()


func _portrait(parent: Control) -> void:
    var card := U.sheet(parent, CARD_BG, 25, 0, 0, 0)
    card.custom_minimum_size.x = 347
    var stack := U.col(card, 0)
    var window := U.layer(stack)
    window.name = "Portrait"
    window.mouse_filter = Control.MOUSE_FILTER_STOP
    window.mouse_default_cursor_shape = Control.CURSOR_DRAG
    window.gui_input.connect(_gesture)
    window.clip_contents = true
    U.stretch(window, true)
    var sky := U.texture(window, _art("backdrop", 0), 0)
    U.fill(sky)
    var viewport := SubViewport.new()
    viewport.own_world_3d = true
    viewport.transparent_bg = true
    viewport.size = Vector2i(728, 820)
    viewport.msaa_3d = Viewport.MSAA_4X
    viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
    viewport.handle_input_locally = false
    window.add_child(viewport)
    view = Camera3D.new()
    viewport.add_child(view)
    view.projection = Camera3D.PROJECTION_ORTHOGONAL
    view.current = true
    view.size = 2.09
    view.position = Vector3(0., 1.94, 5.6)
    view.look_at(Vector3(0., .873, 0.))
    var world := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color.TRANSPARENT
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("d4eaff")
    env.ambient_light_energy = .71
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_exposure = .827
    env.tonemap_white = 5.
    world.environment = env
    viewport.add_child(world)
    for source in [[Vector3(-44., -31., 0.), "fff0ce", 1.28], [Vector3(-24., 147., 0.), "fff8e4", .47]]:
        var sun := DirectionalLight3D.new()
        viewport.add_child(sun)
        sun.rotation_degrees = source[0]
        sun.light_color = Color(source[1])
        sun.light_energy = source[2]
    model = Actor.new()
    viewport.add_child(model)
    model.setup("player", draft.outfit)
    _turn = -.19
    model.rotation.y = _turn
    app.Props.shade(model, 1.11, .85, .006)
    var drawing := U.texture(window, viewport.get_texture(), 0)
    U.fill(drawing)
    _zoom = false
    _zoom_button = U.round_btn(window, "find", "Look closer", _zoom_in, 39, U.WHITE, U.PINE)
    _zoom_button.name = "PortraitZoom"
    U.anchor(_zoom_button, Control.PRESET_TOP_RIGHT, Vector2(39, 39), Vector2(-13, 13))
    var bar := U.row(U.pad(stack, 10, 8), 14, BoxContainer.ALIGNMENT_CENTER)
    U.round_btn(bar, "left", "Turn left", _spin.bind(-1.), 39, U.WHITE, U.PINE).name = "TurnLeft"
    U.txt(bar, "Drag to turn", 17, U.DARK, 820, HORIZONTAL_ALIGNMENT_CENTER)
    U.round_btn(bar, "right", "Turn right", _spin.bind(1.), 39, U.WHITE, U.PINE).name = "TurnRight"
    _pose = 1.06


func _spin(direction: float) -> void:
    _turn += direction * PI * .5


func _zoom_in() -> void:
    _zoom = not _zoom
    _zoom_button.icon = U.Ink.line("minus" if _zoom else "find", U.PINE)
    _zoom_button.tooltip_text = "View outfit" if _zoom else "Look closer"


func _gesture(event: InputEvent) -> void:
    if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
        _turn += event.relative.x * .018
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP and not _zoom:
            _zoom_in()
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and _zoom:
            _zoom_in()


func animate(dt: float) -> void:
    if not is_instance_valid(model) or not model.is_inside_tree():
        return
    var rate := 1. - exp(-14.7 * dt)
    _pose = maxf(0., _pose - dt)
    model.rotation.y = lerp_angle(model.rotation.y, _turn, rate)
    _glance = maxf(0., _glance - dt)
    model.pose(0., "watch" if _glance > 0. else ("wave" if _pose > 0. else ""), dt)
    view.size = lerpf(view.size, 1.297 if _zoom else 2.09, rate)
    view.position.y = lerpf(view.position.y, 2.234 if _zoom else 1.94, rate)


func _sample(parent: Control, key: String, index: int) -> Button:
    var compact := key in ["hair", "skin"]
    var height := 43 if compact else (81 if key == "outfit" else 56)
    var c := U.button(parent, "", _pick.bind(key, index), U.FOG, U.PINE, "", height, 0)
    c.tooltip_text = NAMES[key][index] if index or key == "outfit" else "Match the outfit"
    c.name = key + str(index)
    if compact:
        c.custom_minimum_size.x = height
        parent.add_theme_constant_override("separation", 22 if key == "hair" else 32)
    else:
        U.stretch(c)
        var col := U.col(c, 0, BoxContainer.ALIGNMENT_CENTER)
        U.fill(col, 2)
        var icon := U.texture(col, _art(key, index), 47. if key == "outfit" else 42.)
        icon.size_flags_horizontal = U.MID
        if key == "outfit":
            U.txt(col, NAMES[key][index], 15, U.INK, 870, HORIZONTAL_ALIGNMENT_CENTER)
    return c


func _paint(c: Button, key: String, index: int) -> void:
    var selected: bool = draft[key] == index
    var edge := U.PINE if selected else U.CLEAR
    if key in ["hair", "skin"]:
        var fill := U.FOG
        if index:
            var chips: Array = Actor._HAIR if key == "hair" else Actor._SKIN
            fill = Color(chips[index][0])
        var mark := U.WHITE if fill.get_luminance() < .45 else U.DARK
        c.icon = U.Ink.line("spark", U.PINE, true) if not index else (U.Ink.line("check", mark) if selected else null)
        c.add_theme_constant_override("icon_max_width", 22)
        for state in ["normal", "hover", "pressed"]:
            var rim := edge if state == "normal" else U.TEAL
            var base := U.plate(fill, 22, 0, 0, 0, rim, 3 if rim.a > 0. else 0)
            base.content_margin_left = 0
            base.content_margin_right = 0
            c.add_theme_stylebox_override(state, base)
        return
    for state in ["normal", "hover", "pressed"]:
        var bg := U.MINT if selected else U.PAPER
        if state != "normal":
            bg = U.SEA
        c.add_theme_stylebox_override(state, U.plate(bg, 15, 0, 0, 0, edge, 2 if selected else 0))


func _pick(key: String, index: int) -> void:
    draft[key] = index
    _refresh()


func _match() -> void:
    for key in ["skin", "hat", "hair"]:
        draft[key] = 0
    _refresh()


func _try_watch() -> void:
    draft.watch = _watch_button.button_pressed
    _glance = 1.8 if draft.watch else 0.
    _refresh()


func _try_visor() -> void:
    draft.visor = _visor_button.button_pressed
    _refresh()

func _refresh() -> void:
    for key in NAMES:
        _labels[key].text = NAMES[key][draft[key]]
        for index in _buttons[key].size():
            _paint(_buttons[key][index], key, index)
    if draft.outfit != model.style:
        model.set_style(draft.outfit)
    model.set_features(draft.hair, draft.skin, draft.hat)
    model.set_watch(draft.watch,app.modules.watch.band)
    if draft.watch: model.watch_levels(app.modules.watch.readings.levels)
    _watch_button.set_pressed_no_signal(draft.watch)
    _watch_button.tooltip_text = "Take off the watch" if draft.watch else "Wear to see CPU, memory and disk space"
    model.set_visor(draft.visor)
    _visor_button.set_pressed_no_signal(draft.visor)
    _visor_button.tooltip_text = "Take off the headset" if draft.visor else "Wear to see virtual screens on the island"


func _apply() -> void:
    for key in NAMES:
        app.db.settings[key] = draft[key]
    app.stage.features(true)
    app.set_visor(draft.visor,false)
    app.modules.watch.equip(draft.watch,-1,false)
    app.db.remember()
    app.close_all()
    app.sound.cue("success")
    app.toast("Wearing " + NAMES.outfit[app.stage.player.style], "check")


# Draw these small stickers from the model's real fabric palette. Cache once
# so the panel can be reopened without re-rasterising its art.
func _art(key: String, index: int) -> Texture2D:
    var tag := key + str(index)
    if not _textures.has(tag):
        var parts := ""
        var width := 192
        var bounds := "0 0 72 62"
        if key == "outfit":
            parts = _shirt(PALETTES[index])
        elif key == "hat":
            parts = _hat(index)
        else:
            bounds = "0 0 350 350"
            width = 700
            parts = """
            <circle cx="175" cy="174" r="153" fill="#eef6da"/>
            <path d="M24 198 Q80 168 183 189 T326 182 Q310 312 175 328 Q43 316 24 198" fill="#edebc2"/>
            <path d="M19 184h38m218 3h51M60 160h23m181-7h21" stroke="#fffbe6" stroke-linecap="round" stroke-width="5"/>
            <path d="M55 68q3 17 16 17q-13 2-16 17q-2-15-15-17q14 0 15-17M295 218q2 17 15 17q-13 1-15 17q-2-15-16-17q14-1 16-17" fill="#f8b957"/>
            <path d="M41 115q1 8 8 8q-7 1-8 8q-1-7-8-8q7-1 8-8M284 67q2 13 13 14q-11 1-13 14q-2-12-13-14q10-2 13-14" fill="#fff"/>
            """
        var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%s">%s</svg>' % [width, width, bounds, parts]
        var img := Image.new()
        if img.load_svg_from_string(svg) != OK:
            return U.Ink.line("spark", U.PINE)
        img.fix_alpha_edges()
        img.generate_mipmaps()
        _textures[tag] = ImageTexture.create_from_image(img)
    return _textures[tag]


func _shirt(p: Array) -> String:
    return """
    <path d="M22 7Q36 1 50 7L67 19Q69 22 66 26L58 36Q55 38 52 35L49 32V52Q49 57 45 57H26Q22 57 22 52V32L19 35Q16 38 13 35L5 25Q3 21 6 18Z" fill="#%s"/>
    <path d="M22 7Q36 1 50 7L66 18Q68 20 65 24L58 32Q55 34 52 32L49 28V49Q49 52 45 52H26Q22 52 22 49V28L19 32Q16 34 13 31L6 22Q4 19 7 17Z" fill="#%s"/>
    <path d="M25 6Q35 1 47 6C48 20 24 20 25 6Z" fill="#%s"/>
    <path d="M28 5Q36 2 44 5C43 13 29 13 28 5Z" fill="#%s"/>
    <path d="M8 25l8-7m47 7l-8-7M35 18v32" stroke="#%s" stroke-width="3" stroke-linecap="round"/>
    <rect x="38" y="22" rx="2" width="9" height="7" fill="#%s"/>
    """ % [p[0], p[1], p[3], p[0], p[2], p[4]]


func _hat(index: int) -> String:
    return [
        '<path d="M36 5Q38 27 60 31Q39 34 36 57Q33 34 12 31Q32 28 36 5" fill="#219d89"/><circle cx="58" cy="11" r="5" fill="#fbb543"/>',
        '<path d="M12 41Q9 8 36 8Q63 8 60 42" fill="#f36a48"/><path d="M17 37Q36 31 55 37Q76 54 36 54Q-4 54 17 37" fill="#ce482b"/><circle cx="36" cy="24" r="9" fill="#fff5db"/><path d="M31 20q9 0 10 8q-9 1-10-8" fill="#198a76"/>',
        '<g fill="#87512d"><circle cx="16" cy="20" r="14"/><circle cx="56" cy="20" r="14"/><path d="M11 53Q9 16 36 16Q63 16 61 53Q37 46 11 53"/></g><g fill="#f2768f"><circle cx="23" cy="27" r="5"/><circle cx="49" cy="27" r="5"/></g>',
        '<path d="M36 49Q16 21 6 15Q34 12 36 36Q44 7 67 13Q57 36 39 36L38 50Z" fill="#5eaa3f"/><path d="M36 40Q13 33 6 15Q29 15 36 40" fill="#98ca42"/>',
        '<ellipse cx="36" cy="42" rx="35" ry="13" fill="#ecb551"/><path d="M13 40Q17 8 36 8Q55 8 59 40Q37 49 13 40" fill="#ffda78"/><path d="M14 33Q36 41 58 33L59 41Q36 49 13 41" fill="#dc5c43"/>',
        '<path d="M11 51Q6 10 36 10Q66 10 61 51L53 39L50 45L43 33L37 41L29 32Q24 42 11 51" fill="#915332"/><path d="M21 26Q25 19 32 18" fill="none" stroke="#c0834b" stroke-width="5" stroke-linecap="round"/>'
    ][index]

