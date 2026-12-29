extends SubViewport
## A static model in a local window. Redraw only on resize or interaction.
const U := preload("res://ui/paint.gd")
const START := Vector2(-.70, .50)
const STEP := 1.2

var _photo: TextureRect
var _camera := Camera3D.new()
var _angle := START
var _zoom := 1.
var _pan := Vector2.ZERO


func setup(photo: TextureRect, actions: Control, model: Dictionary) -> void:
    name = "PluginWindowModel"
    _photo = photo
    own_world_3d = true
    transparent_bg = true
    msaa_3d = Viewport.MSAA_4X
    gui_disable_input = true
    photo.add_child(self)
    var pivot := Node3D.new()
    var bounds: AABB = model.bounds
    pivot.scale = Vector3.ONE / bounds.size.length()
    pivot.position = -bounds.get_center() * pivot.scale
    add_child(pivot)
    pivot.add_child(model.scene)
    _camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    _camera.environment = Environment.new()
    _camera.environment.background_mode = Environment.BG_COLOR
    _camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    U.bind_color(_camera.environment, ^"ambient_light_color", &"character_preview.ambient_light")
    _camera.environment.ambient_light_energy = .56
    add_child(_camera)
    for source in [[Vector3(-48., -32., 0.), &"character_preview.key_light", 1.08],
            [Vector3(-26., 148., 0.), &"character_preview.fill_light", .48]]:
        var light := DirectionalLight3D.new()
        light.rotation_degrees = source[0]
        U.bind_color(light, ^"light_color", source[1])
        light.light_energy = source[2]
        _camera.add_child(light)
    U.round_btn(actions, "minus", L10n.text("Zoom out"), _magnify.bind(1. / STEP)).name = "PluginModelZoomOut"
    U.round_btn(actions, "plus", L10n.text("Zoom in"), _magnify.bind(STEP)).name = "PluginModelZoomIn"
    U.round_btn(actions, "reload", L10n.text("Reset view"), _reset).name = "PluginModelReset"
    photo.mouse_filter = Control.MOUSE_FILTER_STOP
    photo.mouse_force_pass_scroll_events = false
    photo.focus_mode = Control.FOCUS_ALL
    photo.accessibility_description = L10n.text("Drag to turn")
    photo.mouse_default_cursor_shape = Control.CURSOR_DRAG
    photo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    photo.texture = get_texture()
    photo.resized.connect(_draw_view)
    photo.gui_input.connect(_gesture)
    U.watch_palette(photo, _draw_view)
    _draw_view()


func _draw_view() -> void:
    if not is_inside_tree(): return
    var extent := _photo.size.max(Vector2.ONE)
    var pixels := Vector2(U.pixel_rect(_photo).size).max(extent)
    size = Vector2i((pixels * minf(1.5, 1536. / maxf(pixels.x, pixels.y))).ceil())
    _camera.size = 1.08 / (_zoom * minf(1., extent.aspect()))
    # Keep the centre reachable when inspecting a detail near an edge.
    var limit := Vector2.ONE * .54 * maxf(0., 1. - 1. / _zoom)
    _pan = _pan.clamp(-limit, limit)
    _camera.h_offset = _pan.x
    _camera.v_offset = -_pan.y
    var direction := Vector3.BACK.rotated(Vector3.RIGHT, -_angle.y).rotated(Vector3.UP, _angle.x)
    _camera.look_at_from_position(direction * 2., Vector3.ZERO)
    render_target_update_mode = SubViewport.UPDATE_ONCE


func _reset() -> void:
    _angle = START
    _zoom = 1.
    _pan = Vector2.ZERO
    _draw_view()


func _magnify(factor: float, anchor := Vector2.ZERO) -> void:
    var previous := _zoom
    _zoom = clampf(_zoom * factor, .5, 6.)
    _pan += anchor * (_camera.size / maxf(1., _photo.size.y)) * (1. - previous / _zoom)
    _draw_view()


func _orbit(delta: Vector2) -> void:
    _angle.x = wrapf(_angle.x - delta.x, -PI, PI)
    _angle.y = clampf(_angle.y + delta.y, -1.56, 1.56)
    _draw_view()


func _gesture(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed:
        match event.button_index:
            MOUSE_BUTTON_LEFT:
                _photo.grab_focus()
                if event.double_click: _reset()
            MOUSE_BUTTON_WHEEL_UP: _magnify(STEP, event.position - _photo.size * .5)
            MOUSE_BUTTON_WHEEL_DOWN: _magnify(1. / STEP, event.position - _photo.size * .5)
            _: return
    elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
        if event.shift_pressed:
            _pan -= event.relative * (_camera.size / maxf(1., _photo.size.y))
            _draw_view()
        else:
            _orbit(event.relative * (TAU / maxf(1., _photo.size.x)))
    elif event is InputEventMagnifyGesture:
        _magnify(event.factor, event.position - _photo.size * .5)
    elif event is InputEventKey and event.pressed and not event.is_command_or_control_pressed() and not event.alt_pressed:
        match event.keycode:
            KEY_LEFT: _orbit(Vector2.LEFT * .15)
            KEY_RIGHT: _orbit(Vector2.RIGHT * .15)
            KEY_UP: _orbit(Vector2.UP * .15)
            KEY_DOWN: _orbit(Vector2.DOWN * .15)
            KEY_PLUS, KEY_EQUAL, KEY_KP_ADD: _magnify(STEP)
            KEY_MINUS, KEY_KP_SUBTRACT: _magnify(1. / STEP)
            KEY_HOME: _reset()
            _: return
    else: return
    _photo.accept_event()
