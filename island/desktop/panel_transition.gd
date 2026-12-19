extends Node2D
## The live window, including its chrome, projected around the client quad
## that connects the island screen to the flat layout.
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")
const Surface := preload("res://desktop/monitor_surface.gd")
const View := preload("res://desktop/flat_window.gd")
const CORNERS: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
const NEAR_DEPTH := .05

var _world := PackedVector3Array()
var _view: View
var _capture: SubViewport
var _flatness := 0.
var _tween: Tween
var _on_return: Callable
var _projection := ShaderMaterial.new()

func _ready() -> void:
    hide()
    texture_filter = TEXTURE_FILTER_LINEAR
    _projection.shader = preload("res://desktop/panel_transition.gdshader")
    material = _projection
    U.watch_draw(self)

static func seconds(settings: Variant) -> float:
    if Motion.preferences(settings).style == "instant": return 0.
    return U.seconds(Config.number("desktop.spatial", "panel_transition_seconds", .20, 0., 1.))

static func project(screen: Surface, camera: Camera3D) -> PackedVector3Array:
    if not camera or not screen.panel.visible: return []
    var pose := screen.panel.global_transform
    var eye := camera.get_camera_transform()
    if (eye.origin - pose.origin).dot(pose.basis.z) <= 0.: return []
    var center_depth := -eye.basis.z.dot(pose.origin - eye.origin)
    if center_depth <= camera.near: return []
    var corners := PackedVector3Array()
    for corner: Vector2 in CORNERS:
        var offset := (corner - Vector2(.5, .5)) * screen.content
        var world := pose * Vector3(offset.x, -offset.y, 0.)
        var depth := -eye.basis.z.dot(world - eye.origin)
        if depth <= camera.near: return []
        var weight := depth / center_depth if camera.projection != Camera3D.PROJECTION_ORTHOGONAL else 1.
        var at := camera.unproject_position(world) * weight
        corners.append(Vector3(at.x, at.y, weight))
    return corners

func play(world: PackedVector3Array, view: View, duration: float, on_return := Callable()) -> bool:
    if not view.source.has_area() or not view._texture: return false
    var target := 0. if on_return.is_valid() else 1.
    if _view != view:
        finish()
        _world = world
        _view = view
        _capture = view.begin_capture()
        _flatness = 1. - target
    _on_return = on_return
    if _tween: _tween.kill()
    var travel_time := duration * absf(target - _flatness)
    if is_zero_approx(travel_time):
        complete()
        return true
    show()
    queue_redraw()
    _tween = create_tween().set_ignore_time_scale(true)
    _tween.tween_method(_advance, _flatness, target, travel_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
    _tween.finished.connect(complete)
    return true

func returning() -> bool:
    return _on_return.is_valid()

func hold(pressed: bool) -> void:
    if not _tween: return
    if pressed: _tween.pause()
    else: _tween.play()

func client_hit(point: Vector2, grabbed := false) -> Dictionary:
    if not is_instance_valid(_view) or not _view.is_visible_in_tree() or not _view.source.has_area(): return {}
    var client := _view.display_rect
    var quad := _project_frame(client, client)
    var origin := quad[0]
    var right := quad[1] - origin
    var down := quad[3] - origin
    # Solve the projected position on the same homogeneous plane the
    # shader draws. Dividing the corners first would skew a tilted hit.
    var x := Vector2(right.x, right.y) - point * right.z
    var y := Vector2(down.x, down.y) - point * down.z
    var target := point * origin.z - Vector2(origin.x, origin.y)
    var determinant := x.cross(y)
    if is_zero_approx(determinant): return {}
    var uv := Vector2(target.cross(y), x.cross(target)) / determinant
    if origin.z + right.z * uv.x + down.z * uv.y < NEAR_DEPTH: return {}
    var hit := _view.hit((client.position + client.size * uv) / _view.density, grabbed)
    return hit if grabbed or hit.get("inside", false) else {}

func complete() -> void:
    var on_return := _on_return
    finish()
    if on_return.is_valid(): on_return.call()

func finish() -> void:
    if _tween:
        _tween.kill()
        _tween = null
    if is_instance_valid(_view): _view.end_capture(_capture)
    _view = null
    _capture = null
    _on_return = Callable()
    hide()

func _advance(flatness: float) -> void:
    if not is_instance_valid(_view) or not _view.is_visible_in_tree() or not _view._texture:
        complete()
        return
    _flatness = flatness
    queue_redraw()

func _project_frame(frame: Rect2, client: Rect2) -> PackedVector3Array:
    var quad := PackedVector3Array()
    for corner: Vector2 in CORNERS:
        var pixel := frame.position + corner * frame.size
        var uv := (pixel - client.position) / client.size
        var top := _world[0].lerp(_world[1], uv.x)
        var bottom := _world[3].lerp(_world[2], uv.x)
        var flat := pixel / _view.density
        # Extend the client plane to the title bar and the rest of the frame.
        quad.append(top.lerp(bottom, uv.y).lerp(Vector3(flat.x, flat.y, 1.), _flatness))
    return quad

func _draw() -> void:
    if not is_instance_valid(_view) or not _view.source.has_area(): return
    var frame := _view.capture_bounds(_capture)
    var client := _view.display_rect
    var uv := Rect2((client.position - frame.position) / frame.size, client.size / frame.size)
    var quad := _project_frame(frame, client)
    var points := PackedVector2Array()
    var texcoords := PackedVector2Array()
    for i in CORNERS.size():
        var point := quad[i]
        if point.z >= NEAR_DEPTH:
            points.append(Vector2(point.x, point.y) / point.z)
            texcoords.append(CORNERS[i])
        # A steeply tilted screen can leave part of its extended frame
        # behind the camera. Clip before dividing by depth.
        var next := (i + 1) % CORNERS.size()
        if (point.z < NEAR_DEPTH) != (quad[next].z < NEAR_DEPTH):
            var t := inverse_lerp(point.z, quad[next].z, NEAR_DEPTH)
            var cut := point.lerp(quad[next], t)
            points.append(Vector2(cut.x, cut.y) / NEAR_DEPTH)
            texcoords.append(CORNERS[i].lerp(CORNERS[next], t))
    if points.size() < 3: return
    _projection.set_shader_parameter("depth", Vector4(quad[0].z, quad[1].z, quad[2].z, quad[3].z))
    _projection.set_shader_parameter("client_rect", Vector4(uv.position.x, uv.position.y, uv.end.x, uv.end.y))
    _projection.set_shader_parameter("chrome_opacity", smoothstep(0., .65, _flatness))
    # Keep the vertex tint neutral. The shader samples captured client pixels directly.
    draw_polygon(points, [U.color(&"desktop.transition_texture_tint")], texcoords, _capture.get_texture())
