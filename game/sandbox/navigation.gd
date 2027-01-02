extends RefCounted
## The camera orbits a ground point that can be panned or targeted by zoom.

enum Mode { ISOMETRIC, PERSPECTIVE }

signal mode_changed(value: Mode)

const Config := preload("res://config/game_config.gd")
const ISOMETRIC_PITCH := -35.26438968 * PI / 180.
const SHALLOWEST_PITCH := -PI / 12.
const STEEPEST_PITCH := -PI / 2.
const TURN := PI / 4.
const FLOOR_LIMIT := Vector2(32., 24.)
const GROUND := Plane(Vector3.UP, 0.)
const ZOOM_STEP := 1.1
const MIN_ZOOM := .02
const MAX_ZOOM := 32.
const PERSPECTIVE_FOV := 45.

var mode := Mode.ISOMETRIC
var zoom := 1.
var yaw := TURN
var pitch := ISOMETRIC_PITCH
var view_height := 6.3
var focus_point: Vector3:
    get: return _pivot
var _camera: Camera3D
var _height := 6.3
var _view_yaw := TURN
var _view_pitch := ISOMETRIC_PITCH
var _pivot := Vector3.ZERO
var _posed_mode := -1
var _posed_height := 0.
var _posed_yaw := 0.
var _posed_pitch := 0.
var _posed_pivot := Vector3.ZERO


func setup(camera: Camera3D) -> void:
    _camera = camera
    _posed_mode = -1
    # This camera is posed in _process and during input. Picking must
    # use the same transform immediately when panning or anchoring zoom.
    _camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    _camera.keep_aspect = Camera3D.KEEP_HEIGHT
    _camera.current = true
    configure()
    center()


func configure() -> void:
    _height = Config.number("sandbox.navigation", "view_height", 6.3, 5.8, 9.)


func orbit(direction: int) -> void:
    yaw = wrapf(yaw + direction * TURN, -PI, PI)


func drag_view(delta: Vector2) -> void:
    if not delta.is_finite() or delta.is_zero_approx(): return
    var travel := delta / _view_height_pixels()
    yaw = wrapf(yaw - travel.x * TAU, -PI, PI)
    pitch = clampf(pitch - travel.y * PI, STEEPEST_PITCH, SHALLOWEST_PITCH)
    _view_yaw = yaw
    _view_pitch = pitch
    _pose_camera()


func pan(delta: Vector2, point := Vector2.INF) -> void:
    if not delta.is_finite() or delta.is_zero_approx(): return
    if not point.is_finite(): point = _camera.get_viewport().get_visible_rect().get_center()
    # Keep tracking the drag as either end crosses the edge of the floor.
    var source: Variant = _project_ground(point)
    var target: Variant = _project_ground(point + delta)
    var units := view_height / _view_height_pixels()
    var reach := units * delta.length() * 8.
    var offset: Vector3
    if source is Vector3 and target is Vector3:
        offset = (target - source).limit_length(reach)
    else:
        # At the horizon there may be no ground below the drag. Pan in
        # the horizontal camera axes until both rays meet the ground again.
        offset = Vector3(delta.x, 0., delta.y).rotated(Vector3.UP, _view_yaw) * units
    var next_pivot := _pivot - offset
    if not next_pivot.is_finite(): return
    _pivot = clamp_ground(next_pivot)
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
    var anchor: Variant = ground_at(point)
    zoom = target
    view_height = _height / zoom
    _pose_camera()
    if anchor is Vector3:
        var target_point: Variant = _project_ground(point)
        if target_point is Vector3:
            var next_pivot: Vector3 = _pivot + (anchor - target_point)
            if next_pivot.is_finite():
                _pivot = clamp_ground(next_pivot)
                _pose_camera()


func center() -> void:
    zoom = 1.
    yaw = TURN
    pitch = ISOMETRIC_PITCH
    _pivot = Vector3.ZERO
    advance(0., true)


static func clamp_ground(point: Vector3, margin := Vector2.ZERO) -> Vector3:
    var limit := FLOOR_LIMIT - margin.clamp(Vector2.ZERO, FLOOR_LIMIT)
    return Vector3(clampf(point.x, -limit.x, limit.x), 0., clampf(point.z, -limit.y, limit.y))


func ground_at(point: Vector2, within_floor := true) -> Variant:
    var hit: Variant = _project_ground(point)
    if not within_floor or not hit is Vector3: return hit
    var bounded := clamp_ground(hit)
    return bounded if hit.is_equal_approx(bounded) else null


func _project_ground(point: Vector2) -> Variant:
    if not point.is_finite(): return null
    var ray := _camera.project_ray_normal(point)
    if ray.y >= -.0001: return null
    var hit: Variant = GROUND.intersects_ray(_camera.project_ray_origin(point), ray)
    if not hit is Vector3 or not hit.is_finite(): return null
    var depth: float = -(hit - _camera.global_position).dot(_camera.global_basis.z)
    if depth < _camera.near - .001 or depth > _camera.far: return null
    return Vector3(hit.x, 0., hit.z)


func _view_height_pixels() -> float:
    return maxf(1., _camera.get_viewport().get_visible_rect().size.y)


func is_moving() -> bool:
    # The asymptotic tail need not keep the frame rate up after easing.
    return not is_zero_approx(angle_difference(_view_yaw, yaw)) \
        or not is_equal_approx(_view_pitch, pitch) \
        or not is_equal_approx(view_height, _height / zoom)


func advance(delta: float, reduced_motion: bool) -> void:
    var height := _height / zoom
    if _view_yaw != yaw or _view_pitch != pitch or view_height != height:
        var blend := 1. if reduced_motion else 1. - exp(-14. * delta)
        _view_yaw = yaw if reduced_motion else lerp_angle(_view_yaw, yaw, blend)
        _view_pitch = lerpf(_view_pitch, pitch, blend)
        view_height = lerpf(view_height, height, blend)
    _pose_camera()


func _pose_camera() -> void:
    var lens_changed := mode != _posed_mode or view_height != _posed_height
    if not lens_changed and _view_yaw == _posed_yaw and _view_pitch == _posed_pitch \
            and _pivot == _posed_pivot:
        return
    var basis := Basis(Vector3.UP, _view_yaw) * Basis(Vector3.RIGHT, _view_pitch)
    # Match the size of both projections at the ground focus.
    var distance: float
    if mode == Mode.PERSPECTIVE:
        distance = view_height * .5 / tan(deg_to_rad(PERSPECTIVE_FOV * .5))
        if lens_changed:
            _camera.set_perspective(PERSPECTIVE_FOV, clampf(distance * .02, .01, .1),
                maxf(100., distance + view_height * 2.4))
    else:
        # Back the near plane away from visible floor at wide, shallow views.
        var ground_depth := minf(FLOOR_LIMIT.length() * 2., view_height * .5 / tan(-SHALLOWEST_PITCH))
        distance = maxf(maxf(32., view_height), ground_depth + .2)
        if lens_changed:
            _camera.set_orthogonal(view_height, .1, maxf(100., distance + view_height * 2.4))
    _camera.transform = Transform3D(basis, _pivot + basis.z * distance)
    _posed_mode = mode
    _posed_height = view_height
    _posed_yaw = _view_yaw
    _posed_pitch = _view_pitch
    _posed_pivot = _pivot
