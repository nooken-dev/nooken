extends RefCounted
## Movement stays on the ground. The orthographic view can follow the
## courier or orbit and pan around a point of the player's choosing.

const Config := preload("res://config/game_config.gd")
const DEFAULT_PITCH := -35.8 * PI / 180.
const LOW_PITCH := -20. * PI / 180.
const HIGH_PITCH := -82. * PI / 180.
const TURN := PI / 4.
const GROUND := Plane(Vector3.UP, 0.)
const ZOOM_STEP := .1
const MIN_ZOOM := .5
const MAX_ZOOM := 2.
const PILOT_CLEARANCE := 2.2
const MOUSE := -2
const DIRECTIONS := {
    KEY_W: Vector3.FORWARD, KEY_UP: Vector3.FORWARD,
    KEY_S: Vector3.BACK, KEY_DOWN: Vector3.BACK,
    KEY_A: Vector3.LEFT, KEY_LEFT: Vector3.LEFT,
    KEY_D: Vector3.RIGHT, KEY_RIGHT: Vector3.RIGHT,
}

var zoom := 1.
var yaw := 0.
var pitch := DEFAULT_PITCH
var following := true
var speed := 0.
var destination := Vector3.ZERO
var moving := false
var view_center := Vector3.ZERO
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
    _camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    _camera.keep_aspect = Camera3D.KEEP_HEIGHT
    _camera.near = .1
    _camera.far = 100.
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
    if delta.is_zero_approx(): return
    var travel := delta / _view_height_pixels()
    yaw = wrapf(yaw - travel.x * TAU, -PI, PI)
    pitch = clampf(pitch - travel.y * PI, HIGH_PITCH, LOW_PITCH)
    _view_yaw = yaw
    _view_pitch = pitch
    _pose_camera()


func pan(delta: Vector2) -> void:
    if delta.is_zero_approx(): return
    # Drag the surface under the pointer in the same screen direction.
    # Project the screen displacement onto the ground along the viewing ray.
    var basis := _camera.basis
    var units := _camera.size / _view_height_pixels()
    var offset := (basis.x * delta.x - basis.y * delta.y) * units
    _pivot -= offset - basis.z * (offset.y / basis.z.y)
    following = false
    _pose_camera()


func magnify(steps: float) -> void:
    zoom = _bounded_zoom(zoom + ZOOM_STEP * steps)


func scroll(steps: float, point: Vector2) -> void:
    _zoom_at(zoom + ZOOM_STEP * steps, point)


func pinch(factor: float, point: Vector2) -> void:
    if is_finite(factor) and factor > 0.: _zoom_at(zoom * factor, point)


func _bounded_zoom(value: float) -> float:
    return clampf(snappedf(value, .001), MIN_ZOOM, MAX_ZOOM)


func _zoom_at(value: float, point: Vector2) -> void:
    var target := _bounded_zoom(value)
    if is_equal_approx(target, zoom): return
    var anchor := Vector3.ZERO if following else _project(point)
    zoom = target
    _camera.size = _height / zoom
    _pose_camera()
    if not following:
        _pivot += anchor - _project(point)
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
    _pointer = index
    _press = point
    _cursor = point
    _hold = 0.
    _steering = false
    walk_to(_project(point))


func drag(index: int, point: Vector2) -> bool:
    if _pointer != index: return false
    _cursor = point
    if _press.distance_to(point) > (6. if index == MOUSE else 10.):
        _steering = true
    return true


func release(index: int, point: Vector2) -> bool:
    if not drag(index, point): return false
    if _steering:
        destination = _project(point)
        moving = true
    _pointer = -1
    return true


func _project(point: Vector2) -> Vector3:
    return GROUND.intersects_ray(_camera.project_ray_origin(point), _camera.project_ray_normal(point))


func _view_height_pixels() -> float:
    return maxf(1., _camera.get_viewport().get_visible_rect().size.y)


func advance(delta: float, reduced_motion: bool) -> void:
    if _pointer != -1:
        _hold += delta
        if _hold > .245: _steering = true
        if _steering:
            destination = _project(_cursor)
            moving = true
    var course := Vector3.ZERO
    for code in _keys:
        if code != KEY_SHIFT: course += DIRECTIONS[code]
    # Holding an arrow and its WASD equivalent should never accelerate a diagonal.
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
    _view_yaw = lerp_angle(_view_yaw, yaw, blend)
    _view_pitch = lerpf(_view_pitch, pitch, blend)
    if following:
        _pivot = _pivot.lerp(_pilot.position, 1. if instant else 1. - exp(-11. * delta))
    _camera.size = lerpf(_camera.size, _height / zoom, blend)
    _pose_camera()


func _pose_camera() -> void:
    var basis := Basis(Vector3.UP, _view_yaw) * Basis(Vector3.RIGHT, _view_pitch)
    # Leave space below the courier for the action bar, and enough headroom
    # to see both the pilot and her headgear at a shallow, close view.
    var lift := maxf(_camera.size * .05, PILOT_CLEARANCE * basis.y.y - _camera.size * .44)
    view_center = _pivot + basis.y * lift
    _camera.transform = Transform3D(basis, view_center + basis.z * 32.)


func _destination_feedback(delta: float, reduced: bool) -> void:
    _opacity = move_toward(_opacity, 1. if moving else 0., 1. if reduced else delta * 8.)
    _marker.visible = _opacity > 0.
    if not _marker.visible: return
    _pulse += delta
    # Raise the plane clear of the grass without shifting its projected center.
    var toward_eye := _camera.basis.z
    _marker.position = destination + toward_eye * (.46 / toward_eye.y)
    var radius := 1. if reduced else 1. + .35 * exp(-12. * _pulse) + .035 * sin(_pulse * 8.)
    _marker.scale = Vector3.ONE * radius
    _marker.transparency = 1. - _opacity
