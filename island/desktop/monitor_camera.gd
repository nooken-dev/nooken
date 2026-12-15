extends Camera3D
## A temporary lens leaves the player's orbit, zoom and saved view alone.
const Surface = preload("res://desktop/monitor_surface.gd")
const DURATION := .24
var walking: Camera3D
var neutral: Environment
var _from := Transform3D.IDENTITY
var _target := Transform3D.IDENTITY
var _elapsed := DURATION
var _clearance := .05

func setup(stage) -> void:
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

func _aim(pose: Transform3D, clip: float, animate: bool) -> void:
    _from = global_transform if current else walking.global_transform
    _target = pose
    _elapsed = 0. if animate else DURATION
    _clearance = clip
    make_current()
    _process(0.)

func ready_for_input() -> bool:
    return not current or _elapsed >= DURATION

func hold(pressed: bool) -> void:
    if not ready_for_input():
        set_process(not pressed)

func _process(dt: float) -> void:
    if not current:
        return
    _elapsed = minf(_elapsed + dt, DURATION)
    var k := 1. - pow(1. - _elapsed / DURATION, 3.)
    global_transform = _from.interpolate_with(_target, k)
    # Stop the avatar, a tree or a close wall blocking a captured client.
    near = minf(_clearance, .05 + _clearance * smoothstep(.92, 1., k))
    if ready_for_input():
        set_process(false)

func frame_screen(screen: Surface, sidebar: float, animate := true) -> void:
    var rect := get_viewport().get_visible_rect().size
    var basis3 := screen.global_basis.orthonormalized()
    var size := (screen.aperture + Vector2.ONE * Surface.RIM * 2.) * Vector2(screen.global_basis.x.length(), screen.global_basis.y.length())
    var footer := 0. if sidebar > 0. else 78.
    var room := rect - Vector2(sidebar + 92., footer + 64.)
    var unit := maxf(size.x / room.x, size.y / room.y)
    var offset := Vector2(sidebar, -footer) * .5
    # At close to native size, snap both dimensions and the top-left corner
    # to physical pixels. A half-pixel offset softens every glyph in the frame.
    if sidebar == 0. and screen.pixels != Vector2i.ZERO:
        var device := Vector2(get_window().size) / rect
        var native_unit := screen.content.y * screen.global_basis.y.length() * device.y / screen.pixels.y
        var ratio := native_unit / unit
        if ratio >= 1. and ratio < 1.15:
            unit = native_unit
            var top_left := ((rect - Vector2(0., footer)) * device - Vector2(screen.pixels)) * .5
            var correction := (top_left.round() - top_left) / device
            offset += Vector2(-correction.x, correction.y)
    var distance := unit * rect.y * .5 / tan(deg_to_rad(fov * .5))
    var eye := screen.global_position + basis3 * Vector3(offset.x * unit, offset.y * unit, distance)
    environment = neutral
    set_process(true)
    _aim(Transform3D(basis3, eye), maxf(.03, distance - .055 * screen.global_basis.z.length()), animate)

func frame_group(screens: Dictionary, animate := true) -> void:
    var axes := walking.global_basis.orthonormalized()
    var rect := get_viewport().get_visible_rect().size
    var slope := 2. * tan(deg_to_rad(fov * .5)) / rect.y * (rect * .5 - Vector2(90., 139.))
    var points := PackedVector3Array()
    for screen: Surface in screens.values():
        if not screen.visible:
            continue
        for corner: Vector2 in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
            var p := (screen.aperture * .5 + Vector2.ONE * Surface.RIM) * corner
            points.append(axes.inverse() * screen.to_global(Vector3(p.x, p.y, 0.)))
    if points.is_empty():
        return
    var bounds := AABB(points[0], Vector3.ZERO)
    for p in points:
        bounds = bounds.expand(p)
    var center := bounds.get_center()
    var distance := 1.
    for p in points:
        var gap := p - center
        distance = maxf(distance, gap.z + maxf(absf(gap.x) / slope.x, absf(gap.y) / slope.y))
    environment = null
    set_process(true)
    _aim(Transform3D(axes, axes * (center + Vector3.BACK * distance)), .05, animate)

func restore() -> void:
    set_process(false)
    if current and is_instance_valid(walking) and walking.is_inside_tree():
        walking.make_current()
