extends Window
## The extra viewport samples the same world at its own resolution and cadence.
signal play_requested

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const HANDOFF_SECONDS := .55

var output_rect := {}
var covered := false
var _app
var _camera := Camera3D.new()
var _next_frame := 0
var _period := 0
var _approaching := false


func setup(app, output: String, extent: Vector2i) -> void:
    _app = app
    hide()
    title = "Puffin Bay camera · " + output
    force_native = true
    borderless = true
    size = extent
    physics_object_picking = false
    theme = U.theme()
    world_3d = app.get_viewport().find_world_3d()
    scaling_3d_scale = Config.number("display.companion", "camera_scale", 1., .4, 1.)
    _period = roundi(1000000. / Config.number("display.companion", "camera_fps", 24., 10., 30.))
    app.add_child(self)
    add_child(_camera)
    var live: Camera3D = app.stage.camera
    _camera.current = true
    _camera.fov = live.fov
    _camera.near = live.near
    _camera.far = live.far
    _camera.global_transform = live.global_transform.translated_local(Vector3(0., 3., 5.))
    var source: Environment = live.environment if live.environment else world_3d.environment
    if source:
        var environment := source.duplicate() as Environment
        environment.ssao_enabled = false
        environment.ssil_enabled = false
        environment.volumetric_fog_enabled = false
        environment.sdfgi_enabled = false
        environment.glow_enabled = false
        _camera.environment = environment
    var help := U.sheet(self, U.PAPER, U.R_CONTROL, U.SM, U.XS)
    var controls := U.row(help, U.SM)
    U.wrap(U.txt(controls, L10n.text("Right-drag to look. Middle-drag to pan. Scroll to fly."), U.SMALL))
    U.button(controls, L10n.text("Play here"), func(): play_requested.emit(), U.PINE, U.WHITE, "desktop", U.TOOL)
    help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE)
    var inset := U.px(U.MD)
    help.offset_left = inset
    help.offset_right = inset + help.get_combined_minimum_size().x
    help.offset_top = -inset - help.get_combined_minimum_size().y
    help.offset_bottom = -inset
    window_input.connect(_handle_input)
    show()
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED, get_window_id())


func _process(_delta: float) -> void:
    var now := Time.get_ticks_usec()
    if covered or now < _next_frame: return
    _next_frame = now + _period
    RenderingServer.viewport_set_update_mode(get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)


func approach() -> void:
    if _approaching or covered: return
    _approaching = true
    var start := _camera.global_transform
    var animation := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
    animation.tween_method(func(progress: float):
        _camera.global_transform = start.interpolate_with(_app.stage.camera.global_transform, progress), 0., 1., HANDOFF_SECONDS)


func end_approach() -> void:
    _approaching = false


func _handle_input(event: InputEvent) -> void:
    if _approaching: return
    if event is InputEventMouseMotion:
        if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
            _camera.rotation.x = clampf(_camera.rotation.x - event.relative.y * .004, -1.5, 1.5)
            _camera.rotation.y -= event.relative.x * .004
        elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
            _camera.translate(Vector3(-event.relative.x, event.relative.y, 0.) * .015)
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            var direction := -1. if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.
            _camera.translate(Vector3(0., 0., direction * maxf(event.factor, 1.)))
        elif event.button_index == MOUSE_BUTTON_LEFT and not gui_get_hovered_control():
            play_requested.emit()
    elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ENTER:
        play_requested.emit()
