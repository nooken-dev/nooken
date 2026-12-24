extends Camera3D
## A parked viewpoint in the same game viewport as the display's dock and apps.
signal viewpoint_changed(pose: Transform3D)

const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const HANDOFF_SECONDS := .55

var covered := false
var viewpoint := Transform3D.IDENTITY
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


func setup(live: Camera3D, parked: Transform3D, start: Variant = null) -> void:
    _frame_cap = Config.number("display.companion", "camera_fps", 72., 10., 144.)
    use_refresh(0.)
    current = true
    fov = live.fov
    near = live.near
    far = live.far
    viewpoint = parked
    global_transform = start if start is Transform3D else viewpoint
    var source: Environment = live.environment if live.environment else get_world_3d().environment
    if source:
        environment = source.duplicate() as Environment
        environment.ssao_enabled = false
        environment.ssil_enabled = false
        environment.ssr_enabled = false
        environment.volumetric_fog_enabled = false
        environment.sdfgi_enabled = false
        environment.glow_enabled = false
    # The gameplay view keeps its effects. This view still renders native-size geometry and lighting.
    attributes = CameraAttributesPractical.new()


static func default_view(pose: Transform3D) -> Transform3D:
    return pose.translated_local(Vector3(0., 3., 5.))


func use_refresh(refresh: float, limit := 0.) -> void:
    var rate := nominal_rate(refresh)
    if limit > 0.: rate = minf(rate, limit)
    _period = roundi(1000000. / rate)


func nominal_rate(refresh: float) -> float:
    return minf(refresh, _frame_cap) if refresh > 0. else _frame_cap


func frame_due() -> bool:
    if covered: return false
    var now := Time.get_ticks_usec()
    if now < _next_frame: return false
    # Retain the phase across frames. Skip missed deadlines after a stall.
    if _next_frame == 0: _next_frame = now
    _next_frame += _period * (1 + int(float(now - _next_frame) / _period))
    return true


func approach(target: Callable) -> void:
    _fly(target)


func park() -> void:
    _fly(func(): return viewpoint)


func _fly(target: Callable) -> void:
    if _flight: _flight.kill()
    if U.reduced_motion or covered:
        global_transform = target.call()
        _flight = null
        return
    var start := global_transform
    _flight = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
    _flight.tween_method(func(progress: float):
        global_transform = start.interpolate_with(target.call(), progress), 0., 1., HANDOFF_SECONDS)
    _flight.tween_callback(func(): _flight = null)


func _handle_input(event: InputEvent) -> void:
    if _flight: return
    var moved := false
    if event is InputEventMouseMotion:
        if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
            rotation.x = clampf(rotation.x - event.relative.y * .004, -1.5, 1.5)
            rotation.y -= event.relative.x * .004
            moved = true
        elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
            translate(Vector3(-event.relative.x, event.relative.y, 0.) * .015)
            moved = true
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            var direction := -1. if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.
            translate(Vector3(0., 0., direction * maxf(event.factor, 1.)))
            moved = true
    elif event is InputEventPanGesture:
        translate(Vector3(0., 0., event.delta.y * .05))
        moved = true
    if moved:
        viewpoint = global_transform
        _next_frame = 0
        viewpoint_changed.emit(viewpoint)
