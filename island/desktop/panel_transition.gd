extends Node2D
## A live client quad in canvas coordinates, moving from its projected
## world pose to the flat window's client rectangle.
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")
const Surface := preload("res://desktop/monitor_surface.gd")
const View := preload("res://desktop/flat_window.gd")
const CORNERS: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]

var _start := PackedVector3Array()
var _view: View
var _travel := 0.
var _tween: Tween
var _projection := ShaderMaterial.new()

func _ready() -> void:
    hide()
    texture_filter = TEXTURE_FILTER_LINEAR
    _projection.shader = preload("res://desktop/panel_transition.gdshader")
    material = _projection

static func seconds(settings: Variant) -> float:
    if Motion.preferences(settings).style == "instant": return 0.
    return U.seconds(Config.number("desktop.spatial", "panel_transition_seconds", .20, 0., 1.))

static func project(screen: Surface, camera: Camera3D) -> PackedVector3Array:
    if not camera or not screen.panel.is_visible_in_tree(): return []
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

func play(start: PackedVector3Array, view: View, duration: float) -> void:
    if not view.source.has_area() or not view._texture: return
    _start = start
    _view = view
    _view.modulate.a = 0.
    _travel = 0.
    show()
    queue_redraw()
    _tween = create_tween().set_ignore_time_scale(true)
    _tween.tween_method(_advance, 0., 1., duration)
    _tween.finished.connect(finish)

func finish() -> void:
    if _tween:
        _tween.kill()
        _tween = null
    if is_instance_valid(_view): _view.modulate.a = 1.
    _view = null
    hide()

func _advance(time: float) -> void:
    if not is_instance_valid(_view) or not _view.is_visible_in_tree() or not _view._texture:
        finish()
        return
    _travel = smoothstep(0., 1., time)
    _view.modulate.a = smoothstep(.90, 1., time)
    queue_redraw()

func _draw() -> void:
    if not _view or not _view._texture: return
    var rect := _view.display_rect
    var points := PackedVector2Array()
    var inverse_depth := Vector4.ZERO
    for i in CORNERS.size():
        var target := (rect.position + CORNERS[i] * rect.size) / _view.density
        # Interpolate before dividing by depth so the live image stays
        # planar as the perspective of the world screen flattens out.
        var point := _start[i].lerp(Vector3(target.x, target.y, 1.), _travel)
        points.append(Vector2(point.x, point.y) / point.z)
        inverse_depth[i] = 1. / point.z
    var texture := _view._texture
    var offset := Vector2(_view.source.position) / texture.get_size()
    var extent := Vector2(_view.source.size) / texture.get_size()
    _projection.set_shader_parameter("source_rect", Vector4(offset.x, offset.y, extent.x, extent.y))
    _projection.set_shader_parameter("inverse_depth", inverse_depth)
    draw_polygon(points, [Color.WHITE], CORNERS, texture)
