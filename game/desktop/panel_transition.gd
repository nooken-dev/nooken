extends Node2D
## The live window, including its chrome, projected around the client quad
## that connects the island screen to the flat layout.
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")
const Surface := preload("res://desktop/monitor_surface.gd")
const View := preload("res://desktop/flat_window.gd")
const MODEL := &"LandsideWindowPanel"

var _view: View
var _capture: SubViewport
var _model
var _flatness: float:
    get: return _model.flatness() if _model else 0.
var _on_return: Callable
var _projection := ShaderMaterial.new()

func _ready() -> void:
    set_process(false)
    hide()
    texture_filter = TEXTURE_FILTER_LINEAR
    _projection.shader = preload("res://desktop/panel_transition.gdshader")
    material = _projection
    U.watch_draw(self)

static func seconds(settings: Variant) -> float:
    if U.reduced_motion or Motion.preferences(settings).style == "instant": return 0.
    return U.seconds(Config.number("desktop.spatial", "panel_transition_seconds", .20, 0., 1.))

static func project(screen: Surface, camera: Camera3D) -> PackedVector3Array:
    if not camera or not screen.panel.visible: return []
    return ClassDB.class_call_static(MODEL, &"project", screen.panel.global_transform, screen.content,
        camera.get_camera_transform(), camera.get_camera_projection(), camera.get_viewport().get_visible_rect().size, camera.near)

func play(world: PackedVector3Array, view: View, duration: float, on_return := Callable()) -> bool:
    if not view.source.has_area() or not view._texture: return false
    if _view != view:
        finish()
        _view = view
        _capture = view.begin_capture()
    _on_return = on_return
    if not _model: _model = ClassDB.instantiate(MODEL)
    if not _model.play(world, returning(), duration, Time.get_ticks_usec()):
        complete()
        return true
    show()
    set_process(true)
    queue_redraw()
    return true

func returning() -> bool:
    return _on_return.is_valid()

func hold(pressed: bool) -> void:
    if not visible or not _model: return
    _model.hold(pressed, Time.get_ticks_usec())
    set_process(not pressed)

func client_hit(point: Vector2, grabbed := false) -> Dictionary:
    if not is_instance_valid(_view) or not _view.is_visible_in_tree() or not _view.source.has_area(): return {}
    var local = _model.client_point(_view.display_rect, _view.density, point)
    if local == null: return {}
    var hit := _view.hit(local, grabbed)
    return hit if grabbed or hit.get("inside", false) else {}

func complete() -> void:
    var on_return := _on_return
    finish()
    if on_return.is_valid(): on_return.call()

func finish() -> void:
    set_process(false)
    if _model: _model.clear()
    if is_instance_valid(_view): _view.end_capture(_capture)
    _view = null
    _capture = null
    _on_return = Callable()
    hide()

func _process(_dt: float) -> void:
    if not is_instance_valid(_view) or not _view.is_visible_in_tree() or not _view._texture or _model.advance(Time.get_ticks_usec()):
        complete()
        return
    queue_redraw()

func _draw() -> void:
    if not is_instance_valid(_view) or not _view.source.has_area(): return
    var mesh: Dictionary = _model.mesh(_view.capture_bounds(_capture), _view.display_rect, _view.density)
    if not mesh: return
    _projection.set_shader_parameter("depth", mesh.depth)
    _projection.set_shader_parameter("client_rect", mesh.client)
    _projection.set_shader_parameter("chrome_opacity", mesh.opacity)
    # Keep the vertex tint neutral. The shader samples captured client pixels directly.
    draw_polygon(mesh.points, [U.color(&"desktop.transition_texture_tint")], mesh.uvs, _capture.get_texture())
