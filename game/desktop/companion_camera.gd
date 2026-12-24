extends Window
## Render the shared island from one display's parked viewpoint.
signal viewpoint_changed(pose: Transform3D)
signal play_requested

const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const HANDOFF_SECONDS := .55

var output_rect := {}
var covered := false
var layered: bool:
    get: return get_meta("_puffin_layer_ready", false)
var viewpoint := Transform3D.IDENTITY
var _camera := Camera3D.new()
var _next_frame := 0
var _period := 0
var _frame_cap := 0.
var _flight: Tween


class FrameBudget:
    # Leave room for the active game while its view is missing refresh deadlines.
    var _target := 0.
    var _limit := 0.
    var _next_sample := 0
    var _healthy := 0

    func sample(target: float, ceiling: float, fps: int, now: int) -> float:
        if not is_equal_approx(_target, target) or target <= 0. or ceiling <= 0. or _limit <= 0.:
            _target = target
            _limit = ceiling
            _healthy = 0
            _next_sample = now + 1000
        if now < _next_sample: return minf(_limit, ceiling)
        _next_sample = now + 1000
        if fps < target * .96:
            _healthy = 0
            _limit = maxf(minf(30., ceiling), minf(_limit * .85, target * .9))
        elif fps >= target * .99:
            _healthy += 1
            if _healthy >= 4:
                _limit = minf(ceiling, _limit + 2.)
                _healthy = 0
        else:
            _healthy = 0
        return minf(_limit, ceiling)


func setup(app, output: String, extent: Vector2i, parked: Variant = null, start: Variant = null) -> void:
    hide()
    title = "Puffin Bay camera · " + output
    force_native = true
    borderless = true
    unfocusable = true
    size = extent
    physics_object_picking = false
    world_3d = app.get_viewport().find_world_3d()
    scaling_3d_scale = Config.number("display.companion", "camera_scale", 1., .4, 1.)
    if RenderingServer.get_current_rendering_method() != "gl_compatibility": screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
    _frame_cap = Config.number("display.companion", "camera_fps", 72., 10., 144.)
    use_refresh(0.)
    set_meta("_puffin_layer_output", output)
    app.add_child(self)
    add_child(_camera)
    var live: Camera3D = app.stage.camera
    _camera.current = true
    _camera.fov = live.fov
    _camera.near = live.near
    _camera.far = live.far
    viewpoint = parked if parked is Transform3D else default_view(live.global_transform)
    _camera.global_transform = start if start is Transform3D else viewpoint
    var source: Environment = live.environment if live.environment else world_3d.environment
    if source:
        var environment := source.duplicate() as Environment
        environment.ssao_enabled = false
        environment.ssil_enabled = false
        environment.ssr_enabled = false
        environment.volumetric_fog_enabled = false
        environment.sdfgi_enabled = false
        environment.glow_enabled = false
        _camera.environment = environment
    # The gameplay view keeps its effects. This view still renders native-size geometry and lighting.
    _camera.attributes = CameraAttributesPractical.new()
    RenderingServer.viewport_set_positional_shadow_atlas_size(get_viewport_rid(), 0, false)
    window_input.connect(_handle_input)
    show()
    if not layered:
        DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED, get_window_id())


static func default_view(pose: Transform3D) -> Transform3D:
    return pose.translated_local(Vector3(0., 3., 5.))


func use_refresh(refresh: float, limit := 0.) -> void:
    var rate := nominal_rate(refresh)
    if limit > 0.: rate = minf(rate, limit)
    _period = roundi(1000000. / rate)


func nominal_rate(refresh: float) -> float:
    return minf(refresh, _frame_cap) if refresh > 0. else _frame_cap


func _process(_delta: float) -> void:
    if covered: return
    var now := Time.get_ticks_usec()
    if now < _next_frame: return
    # Retain the phase across frames. Skip missed deadlines after a stall.
    if _next_frame == 0: _next_frame = now
    _next_frame += _period * (1 + int(float(now - _next_frame) / _period))
    RenderingServer.viewport_set_update_mode(get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)


func approach(target: Callable) -> void:
    _fly(target)


func park() -> void:
    _fly(func(): return viewpoint)


func _fly(target: Callable) -> void:
    if _flight: _flight.kill()
    if U.reduced_motion or covered:
        _camera.global_transform = target.call()
        _flight = null
        return
    var start := _camera.global_transform
    _flight = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
    _flight.tween_method(func(progress: float):
        _camera.global_transform = start.interpolate_with(target.call(), progress), 0., 1., HANDOFF_SECONDS)
    _flight.tween_callback(func(): _flight = null)


func _handle_input(event: InputEvent) -> void:
    if _flight: return
    var moved := false
    if event is InputEventMouseMotion:
        if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
            _camera.rotation.x = clampf(_camera.rotation.x - event.relative.y * .004, -1.5, 1.5)
            _camera.rotation.y -= event.relative.x * .004
            moved = true
        elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
            _camera.translate(Vector3(-event.relative.x, event.relative.y, 0.) * .015)
            moved = true
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            var direction := -1. if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.
            _camera.translate(Vector3(0., 0., direction * maxf(event.factor, 1.)))
            moved = true
    elif event is InputEventPanGesture:
        _camera.translate(Vector3(0., 0., event.delta.y * .05))
        moved = true
    elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ENTER:
        play_requested.emit()
    if moved:
        viewpoint = _camera.global_transform
        _next_frame = 0
        viewpoint_changed.emit(viewpoint)
