extends RefCounted
## Preview an enabled playable add-on before selecting it for this island.
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Actor := preload("res://world/people/actor.gd")
const PlayerCharacters := preload("res://plugins/host/player_characters.gd")
const CARD_BG := &"character_preview.background"

var app
var model: Actor
var view: Camera3D
var _turn := 0.
var _pose := 0.
var _zoom := false
var _zoom_button: Button
var _picker: OptionButton
var _play: Button
var _selected := ""


func draw(controller, parent: Control) -> void:
    app = controller
    var roster = app.plugins.player_characters
    _selected = app.args.get("character", roster.current)
    U.txt(parent, L10n.text("Character"), U.BODY, U.INK, U.HEAVY)
    _picker = U.dropdown(parent, L10n.text("Character"))
    _picker.name = "PlayerCharacter"
    _picker.item_selected.connect(_pick)
    _portrait(parent)
    var actions := Layout.flow(parent)
    U.button(actions, L10n.text("Cancel"), app.back, U.CANCEL_FILL, U.ACTIVE_INK).name = "CancelCharacter"
    _play = U.button(actions, L10n.text("Play as character"), _apply, U.ACTIVE, U.ACTIVE_INK, "check")
    U.stretch(_play).name = "PlayCharacter"
    refresh_characters(true)


func refresh_characters(show_error := false) -> void:
    if not is_instance_valid(_picker) or not _picker.is_inside_tree() or app.mode != "player_characters":
        return
    var roster = app.plugins.player_characters
    _picker.clear()
    _picker.add_item(L10n.text("Kitt"))
    _picker.set_item_metadata(0, "")
    for entry: Dictionary in roster.available():
        var index := _picker.item_count
        _picker.add_item(entry.name if entry.name == entry.package else "%s · %s" % [entry.name, entry.package])
        _picker.set_item_metadata(index, entry.id)
        _picker.set_item_tooltip(index, entry.id)
    _picker.disabled = _picker.item_count == 1
    var choice: Dictionary = roster.resolve(_selected)
    if choice.has("error"):
        if show_error: app.toast(choice.error, "help")
        choice = roster.resolve(roster.current)
    _preview(choice)


func _pick(index: int) -> void:
    var choice: Dictionary = app.plugins.player_characters.resolve(_picker.get_item_metadata(index))
    if choice.has("error"):
        app.toast(choice.error, "help")
        refresh_characters()
        return
    _preview(choice)


func _preview(choice: Dictionary) -> void:
    _selected = choice.id
    app.args.character = choice.id
    for index in _picker.item_count:
        if _picker.get_item_metadata(index) == choice.id:
            _picker.select(index)
            break
    model.set_playable_model(choice.model)
    _play.accessibility_name = L10n.text("Play as ") + (L10n.text("Kitt") if choice.id.is_empty() else choice.name)


func _apply() -> void:
    var roster = app.plugins.player_characters
    var choice: Dictionary = roster.resolve(_selected)
    if choice.has("error"):
        app.toast(choice.error, "help")
        refresh_characters()
        return
    var previous: Dictionary = app.db.settings.duplicate()
    if choice.id.is_empty(): app.db.settings.erase(PlayerCharacters.PREFERENCE)
    else: app.db.settings[PlayerCharacters.PREFERENCE] = choice.id
    if not app.db.remember():
        app.db.settings = previous
        app.toast(L10n.text("Couldn’t save the character choice."), "help")
        return
    roster.sync()
    app.close_all()
    app.sound.cue("success")
    app.toast(L10n.text("Playing as ") + (L10n.text("Kitt") if choice.id.is_empty() else choice.name), "check")


func _portrait(parent: Control) -> void:
    var card := U.sheet(parent, CARD_BG, U.R_GROUP, 0, 0)
    U.stretch(card, true)
    U.min_width(card, U.PICKER)
    var stack := U.col(card, 0)
    var window := U.layer(stack)
    window.name = "Portrait"
    window.mouse_filter = Control.MOUSE_FILTER_STOP
    window.mouse_default_cursor_shape = Control.CURSOR_DRAG
    window.gui_input.connect(_gesture)
    window.clip_contents = true
    U.min_height(window, U.TILE_XL)
    U.stretch(window, true)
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
    U.bind_color(env,^"ambient_light_color",&"character_preview.ambient_light")
    env.ambient_light_energy = .71
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_exposure = .827
    env.tonemap_white = 5.
    world.environment = env
    viewport.add_child(world)
    for source in [[Vector3(-44.,-31.,0.),&"character_preview.key_light",1.28],[Vector3(-24.,147.,0.),&"character_preview.fill_light",.47]]:
        var sun := DirectionalLight3D.new()
        viewport.add_child(sun)
        sun.rotation_degrees = source[0]
        U.bind_color(sun,^"light_color",source[1])
        sun.light_energy = source[2]
    model = Actor.new()
    viewport.add_child(model)
    model.setup()
    _turn = -.19
    model.rotation.y = _turn
    app.Props.shade(model, 1.11, .85, .006)
    var drawing := U.texture(window, viewport.get_texture(), 0)
    U.fill(drawing)
    _zoom = false
    _zoom_button = U.round_btn(window, "find", L10n.text("Look closer"), _zoom_in, U.TOOL, U.FACE, U.PINE)
    _zoom_button.name = "PortraitZoom"
    U.anchor(_zoom_button, Control.PRESET_TOP_RIGHT, Vector2.ZERO, Vector2(-U.px(U.MD), U.px(U.MD)))
    var bar := U.row(U.pad(stack, U.SM, U.SM), U.SNUG, BoxContainer.ALIGNMENT_CENTER)
    U.round_btn(bar, "left", L10n.text("Turn left"), _spin.bind(-1.), U.COMPACT, U.FACE, U.PINE).name = "TurnLeft"
    U.trim(U.txt(bar, L10n.text("Drag to turn"), U.CAPTION, U.INK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
    U.round_btn(bar, "right", L10n.text("Turn right"), _spin.bind(1.), U.COMPACT, U.FACE, U.PINE).name = "TurnRight"
    _pose = 1.06


func _spin(direction: float) -> void:
    _turn += direction * PI * .5


func _zoom_in() -> void:
    _zoom = not _zoom
    U.glyph_icon(_zoom_button,"minus" if _zoom else "find",U.PINE)
    _zoom_button.tooltip_text = L10n.text("Show full character") if _zoom else L10n.text("Look closer")
    _zoom_button.accessibility_name = _zoom_button.tooltip_text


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
    model.pose(0., "wave" if _pose > 0. else "", dt)
    view.size = lerpf(view.size, 1.297 if _zoom else 2.09, rate)
    view.position.y = lerpf(view.position.y, 2.234 if _zoom else 1.94, rate)
