extends Camera3D
## A temporary lens leaves the player's orbit, zoom and saved view alone.
const Surface = preload("res://desktop/monitor_surface.gd")
const Config = preload("res://config/game_config.gd")
var _stage
var walking: Camera3D
var neutral: Environment
var _from := Transform3D.IDENTITY
var _target := Transform3D.IDENTITY
var _elapsed := .0
var _duration := .0

func setup(stage) -> void:
    _stage = stage
    process_priority = -1
    set_process(false)
    walking = stage.camera
    fov = walking.fov
    far = walking.far
    # Preserve client colours at close range, independent of the sun and the
    # island's filmic exposure. The walking camera keeps all its effects.
    if stage.light.env:
        neutral = stage.light.env.duplicate()
        neutral.tonemap_mode = Environment.TONE_MAPPER_LINEAR
        neutral.tonemap_exposure = 1.
        neutral.glow_enabled = false
        neutral.adjustment_enabled = false

func _aim(pose: Transform3D, animate: bool) -> void:
    _from = global_transform if current else walking.global_transform
    _target = pose
    _duration = Config.number("desktop.spatial", "camera_transition_seconds", .24, 0., 3.) if animate else .0
    _elapsed = .0
    make_current()
    _process(0.)

func ready_for_input() -> bool:
    return not current or _elapsed >= _duration

func hold(pressed: bool) -> void:
    if not ready_for_input():
        set_process(not pressed)

func _process(dt: float) -> void:
    if not current:
        return
    _elapsed = minf(_elapsed + dt, _duration)
    var k := 1. - pow(1. - _elapsed / _duration, 3.) if _duration > .0 else 1.
    global_transform = _from.interpolate_with(_target, k)
    if ready_for_input():
        set_process(false)

func frame_screen(screen: Surface, sidebar: float, animate := true) -> void:
    var rect := get_viewport().get_visible_rect().size
    var basis3 := screen.global_basis.orthonormalized()
    var size := (screen.aperture + Vector2.ONE * Surface.RIM * 2.) * Vector2(screen.global_basis.x.length(), screen.global_basis.y.length())
    var padding := Config.vector2("desktop.spatial", "focus_padding_px", Vector2(92, 64)).clamp(Vector2.ZERO, rect * .5)
    var room := (rect - Vector2(sidebar, 0.) - padding).max(Vector2.ONE)
    var unit := maxf(size.x / room.x, size.y / room.y)
    var offset := Vector2(sidebar, 0.) * .5
    var distance := unit * rect.y * .5 / tan(deg_to_rad(fov * .5))
    var eye := screen.global_position + basis3 * Vector3(offset.x * unit, offset.y * unit, distance)
    environment = neutral
    set_process(true)
    _aim(Transform3D(basis3, eye), animate)

func frame_group(screens: Dictionary, animate := true) -> void:
    var frames := screens.values().filter(func(screen): return screen.visible)
    if frames: _compose(frames, true, animate)

func frame_walk(frames: Array, recall := true) -> void:
    _compose(frames, false, false)
    if recall:
        for screen in frames: screen.recalled_at = walking.global_position

func _compose(frames: Array, editing: bool, animate: bool) -> void:
    var angle: float = _stage.player.global_rotation.y + PI
    var pitch := Config.number("desktop.spatial", "overview_pitch_degrees", 12., 0., 55.)
    var axes := Basis(Vector3.UP,angle) * Basis(Vector3.RIGHT,-deg_to_rad(pitch))
    var rect := get_viewport().get_visible_rect().size
    var margin := Config.vector2("desktop.spatial", "overview_padding_px", Vector2(90, 152)).max(Vector2.ZERO)
    var slope := 2. * tan(deg_to_rad(fov * .5)) / rect.y * (rect * .5 - margin).max(rect * .25)
    var points := PackedVector3Array()
    points.append(axes.inverse() * _stage.player.global_position)
    for screen: Surface in frames:
        for corner: Vector2 in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
            var p := (screen.aperture * .5 + Vector2.ONE * Surface.RIM) * corner
            points.append(axes.inverse() * screen.to_global(Vector3(p.x, p.y, 0.)))
    # The four frustum planes must contain every tilted corner and the
    # avatar's feet. Solve both sides separately so depth doesn't waste
    # space on one side or cause an asymmetric desk to clip on the other.
    var positive := -Vector2.INF
    var negative := -Vector2.INF
    for p in points:
        var span := Vector2(p.x,p.y) / slope
        positive = positive.max(Vector2.ONE * p.z + span)
        negative = negative.max(Vector2.ONE * p.z - span)
    var focus := (positive-negative) * slope * .5
    var depth := (positive+negative) * .5
    var center := Vector3(focus.x,focus.y,points[0].z)
    var distance := maxf(6., maxf(depth.x,depth.y) - center.z)
    if not editing:
        _stage.frame_screens(angle, axes * center, distance, pitch)
        return
    environment = null
    set_process(true)
    _aim(Transform3D(axes, axes * (center + Vector3.BACK * distance)), animate)

func restore() -> void:
    set_process(false)
    if current and is_instance_valid(walking) and walking.is_inside_tree():
        walking.make_current()
