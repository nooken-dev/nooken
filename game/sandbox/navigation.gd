extends RefCounted
## Movement stays on the ground while the camera follows the courier
## or orbits a point of the player's choosing.

enum Mode { ISOMETRIC, PERSPECTIVE }

signal mode_changed(value: Mode)

const Config := preload("res://config/game_config.gd")
const DEFAULT_PITCH := -35.8 * PI / 180.
const ISOMETRIC_PITCH := -35.26438968 * PI / 180.
const TURN := PI / 4.
const GROUND := Plane(Vector3.UP, 0.)
const ZOOM_STEP := 1.1
const MIN_ZOOM := .02
const MAX_ZOOM := 32.
const PERSPECTIVE_FOV := 45.
const PILOT_CLEARANCE := 2.2
const MOUSE := -2
const DIRECTIONS := {
    KEY_W: Vector3.FORWARD, KEY_UP: Vector3.FORWARD,
    KEY_S: Vector3.BACK, KEY_DOWN: Vector3.BACK,
    KEY_A: Vector3.LEFT, KEY_LEFT: Vector3.LEFT,
    KEY_D: Vector3.RIGHT, KEY_RIGHT: Vector3.RIGHT,
}

var mode := Mode.ISOMETRIC
var zoom := 1.
var yaw := 0.
var pitch := DEFAULT_PITCH
var following := true
var speed := 0.
var destination := Vector3.ZERO
var moving := false
var view_height := 6.3
var view_center := Vector3.ZERO
var focus_point: Vector3:
    get: return _pivot
var _camera: Camera3D
var _pilot: Node3D
var _marker := MeshInstance3D.new()
var _walk := 2.8
var _run := 4.8
var _height := 6.3
var _keys := {}
var _velocity := Vector3.ZERO
var _view_yaw := 0.
var _view_pitch := DEFAULT_PITCH
var _pivot := Vector3.ZERO
var _pointer := -1
var _cursor := Vector2.ZERO
var _press := Vector2.ZERO
var _hold := 0.
var _steering := false
var _pulse := 0.
var _opacity := 0.


func setup(pilot: Node3D, camera: Camera3D) -> void:
    _camera = camera
    _pilot = pilot
    # This camera is posed in _process and during input. Picking must
    # use the same transform immediately when panning or anchoring zoom.
    _camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    _camera.keep_aspect = Camera3D.KEEP_HEIGHT
    _camera.current = true
    _marker.name = "Destination"
    var disc := PlaneMesh.new()
    disc.size = Vector2.ONE
    var material := ShaderMaterial.new()
    material.shader = preload("res://sandbox/destination.gdshader")
    disc.material = material
    _marker.mesh = disc
    _marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _marker.hide()
    _camera.get_parent().add_child(_marker)
    configure()
    _view(0., true)


func configure() -> void:
    _walk = Config.number("sandbox.navigation", "walk_speed", 2.8, .5, 6.)
    _run = maxf(_walk, Config.number("sandbox.navigation", "run_speed", 4.8, .5, 10.))
    _height = Config.number("sandbox.navigation", "view_height", 6.3, 5.8, 9.)


func orbit(direction: int) -> void:
    yaw = wrapf(yaw + direction * TURN, -PI, PI)


func drag_view(delta: Vector2) -> void:
    if not delta.is_finite() or delta.is_zero_approx(): return
    var travel := delta / _view_height_pixels()
    yaw = wrapf(yaw - travel.x * TAU, -PI, PI)
    pitch = wrapf(pitch - travel.y * PI, -PI, PI)
    _view_yaw = yaw
    _view_pitch = pitch
    _pose_camera()


func pan(delta: Vector2, point := Vector2.INF) -> void:
    if not delta.is_finite() or delta.is_zero_approx(): return
    if not point.is_finite(): point = _camera.get_viewport().get_visible_rect().get_center()
    var source: Variant = ground_at(point)
    var target: Variant = ground_at(point + delta)
    var units := view_height / _view_height_pixels()
    var reach := units * delta.length() * 8.
    var offset: Vector3
    if source is Vector3 and target is Vector3:
        offset = (target - source).limit_length(reach)
    else:
        # At the horizon there may be no ground below the drag. Pan in
        # the horizontal camera axes until both rays meet the ground again.
        var vertical := -delta.y if sin(_view_pitch) > 0. else delta.y
        offset = Vector3(delta.x, 0., vertical).rotated(Vector3.UP, _view_yaw) * units
    var next_pivot := _pivot - offset
    if not next_pivot.is_finite(): return
    _pivot = next_pivot
    following = false
    _pose_camera()


func set_mode(value: Mode) -> void:
    var changed := mode != value
    mode = value
    _pose_camera()
    if changed: mode_changed.emit(mode)


func isometric_preset() -> void:
    yaw = TURN
    pitch = ISOMETRIC_PITCH
    _view_yaw = yaw
    _view_pitch = pitch
    set_mode(Mode.ISOMETRIC)


func toggle_mode() -> void:
    set_mode(Mode.ISOMETRIC if mode == Mode.PERSPECTIVE else Mode.PERSPECTIVE)


func magnify(steps: float) -> void:
    if is_finite(steps): zoom = _stepped_zoom(steps)


func scroll(steps: float, point: Vector2) -> void:
    if is_finite(steps): _zoom_at(_stepped_zoom(steps), point)


func pinch(factor: float, point: Vector2) -> void:
    if is_finite(factor) and factor > 0.:
        _zoom_at(clampf(zoom * factor, MIN_ZOOM, MAX_ZOOM), point)


func _stepped_zoom(steps: float) -> float:
    # One notch applies the same relative change at any scale.
    return clampf(zoom * pow(ZOOM_STEP, clampf(steps, -96., 96.)), MIN_ZOOM, MAX_ZOOM)


func _zoom_at(target: float, point: Vector2) -> void:
    if is_equal_approx(target, zoom): return
    var anchor: Variant = null if following else ground_at(point)
    zoom = target
    view_height = _height / zoom
    _pose_camera()
    if anchor is Vector3:
        var target_point: Variant = ground_at(point)
        if target_point is Vector3:
            _pivot += anchor - target_point
            _pose_camera()


func center() -> void:
    zoom = 1.
    yaw = 0.
    pitch = DEFAULT_PITCH
    following = true
    _view(0., true)


func cancel() -> void:
    _keys.clear()
    stop_steering()
    moving = false
    _velocity = Vector3.ZERO
    speed = 0.


func stop_steering() -> void:
    _pointer = -1


func walk_to(point: Vector3) -> void:
    if not point.is_finite(): return
    _keys.clear()
    destination = point
    moving = true
    _pulse = 0.


func key(event: InputEventKey) -> bool:
    var code := event.physical_keycode if event.physical_keycode else event.keycode
    if code not in DIRECTIONS and code != KEY_SHIFT: return false
    if event.pressed:
        _keys[code] = true
        if code != KEY_SHIFT:
            _pointer = -1
            moving = false
    else:
        _keys.erase(code)
    return true


func press(index: int, point: Vector2) -> void:
    if _pointer != -1: return
    var hit: Variant = ground_at(point)
    if not hit is Vector3: return
    _pointer = index
    _press = point
    _cursor = point
    _hold = 0.
    _steering = false
    walk_to(hit)


func drag(index: int, point: Vector2) -> bool:
    if _pointer != index: return false
    _cursor = point
    if _press.distance_to(point) > (6. if index == MOUSE else 10.):
        _steering = true
    return true


func release(index: int, point: Vector2) -> bool:
    if not drag(index, point): return false
    if _steering: _steer(point)
    _pointer = -1
    return true


func ground_at(point: Vector2) -> Variant:
    if not point.is_finite(): return null
    var ray := _camera.project_ray_normal(point)
    if absf(ray.y) < .0001: return null
    var hit: Variant = GROUND.intersects_ray(_camera.project_ray_origin(point), ray)
    if not hit is Vector3 or not hit.is_finite(): return null
    var depth: float = -(hit - _camera.global_position).dot(_camera.global_basis.z)
    if depth < _camera.near - .001 or depth > _camera.far: return null
    return Vector3(hit.x, 0., hit.z)


func _steer(point: Vector2) -> void:
    var hit: Variant = ground_at(point)
    if hit is Vector3:
        destination = hit
        moving = true


func _view_height_pixels() -> float:
    return maxf(1., _camera.get_viewport().get_visible_rect().size.y)


func advance(delta: float, reduced_motion: bool) -> void:
    if _pointer != -1:
        _hold += delta
        if _hold > .245: _steering = true
        if _steering: _steer(_cursor)
    var course := Vector3.ZERO
    for code in _keys:
        if code != KEY_SHIFT: course += DIRECTIONS[code]
    # Holding an arrow and its WASD equivalent should never accelerate a diagonal.
    if sin(_view_pitch) > 0.: course.z *= -1.
    course = course.clamp(-Vector3.ONE, Vector3.ONE).normalized().rotated(Vector3.UP, _view_yaw)
    var pace := _run if _keys.has(KEY_SHIFT) else _walk
    var distance := 0.
    if moving:
        var remaining := destination - _pilot.position
        distance = remaining.length()
        course = remaining.normalized()
        # Brake before the marker. Use a smaller radius for a released tap
        # so the final footfall lands exactly where the player pointed.
        pace = minf(_run, sqrt(2. * 24. * distance))
        if _steering and _pointer != -1:
            pace *= smoothstep(.08, .8, distance)
    _velocity = _velocity.move_toward(course * pace, 26. * delta)
    var step := _velocity * delta
    if moving and (distance < .018 or step.dot(course) >= distance):
        _pilot.position = destination
        _velocity = Vector3.ZERO
        moving = false
    else:
        _pilot.position += step
    speed = _velocity.length()
    if speed > .025:
        var facing := atan2(_velocity.x, _velocity.z)
        _pilot.rotation.y = rotate_toward(_pilot.rotation.y, facing, 18. * delta)
    _view(delta, reduced_motion)
    _destination_feedback(delta, reduced_motion)


func _view(delta: float, instant: bool) -> void:
    var blend := 1. if instant else 1. - exp(-14. * delta)
    _view_yaw = yaw if instant else lerp_angle(_view_yaw, yaw, blend)
    _view_pitch = pitch if instant else lerp_angle(_view_pitch, pitch, blend)
    if following:
        _pivot = _pivot.lerp(_pilot.position, 1. if instant else 1. - exp(-11. * delta))
    view_height = lerpf(view_height, _height / zoom, blend)
    _pose_camera()


func _pose_camera() -> void:
    var basis := Basis(Vector3.UP, _view_yaw) * Basis(Vector3.RIGHT, _view_pitch)
    # Match the framing of both projections at the focus depth. Keep
    # the orbit point in view even when zooming in on part of the pilot.
    var lift := clampf(PILOT_CLEARANCE * basis.y.y - view_height * .44,
        view_height * .05, view_height * .2)
    view_center = _pivot + basis.y * lift
    var distance: float
    if mode == Mode.PERSPECTIVE:
        distance = view_height * .5 / tan(deg_to_rad(PERSPECTIVE_FOV * .5))
        _camera.set_perspective(PERSPECTIVE_FOV, clampf(distance * .02, .01, .1),
            maxf(100., distance + view_height * 2.4))
    else:
        distance = maxf(32., view_height)
        _camera.set_orthogonal(view_height, .1, maxf(100., distance + view_height * 2.4))
    _camera.transform = Transform3D(basis, view_center + basis.z * distance)


func _destination_feedback(delta: float, reduced: bool) -> void:
    _opacity = move_toward(_opacity, 1. if moving else 0., 1. if reduced else delta * 8.)
    _marker.visible = _opacity > 0.
    if not _marker.visible: return
    _pulse += delta
    # Offset along the viewing ray to keep the projected center fixed.
    # Cap the move at grazing angles and keep it in front of the eye.
    var toward_eye := _camera.basis.z
    var limit := 2.
    if mode == Mode.PERSPECTIVE:
        var offset := _camera.position - destination
        limit = minf(limit, offset.length() * .4)
        toward_eye = offset.normalized()
    _marker.position = destination + toward_eye * minf(limit, .46 / maxf(.001, absf(toward_eye.y)))
    var radius := 1. if reduced else 1. + .35 * exp(-12. * _pulse) + .035 * sin(_pulse * 8.)
    _marker.scale = Vector3.ONE * radius
    _marker.transparency = 1. - _opacity
