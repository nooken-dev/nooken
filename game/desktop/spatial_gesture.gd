extends CanvasLayer
## Walking-view gestures never send a native click. A tap opens the app,
## a drag changes its world pose, and both paths own the original release.
const MODEL := &"NookenSpatialGesture"
const Platform = preload("res://desktop/platform.gd")
const U = preload("res://ui/paint.gd")
const Surface = preload("res://desktop/monitor_surface.gd")
const Config = preload("res://config/game_config.gd")
const CORNERS := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
const IDLE := &"desktop.monitor_gesture_chip"

var desk
var _available := false
var _capture
# The captured window's pose at the press: it returns there when a plugin screen takes it.
var _pose := Transform3D.IDENTITY
# Pressed on a board or display showing a window: {"id", "start", "at"} until the pointer moves.
var _lift := {}
# This drag pulled its window off that screen, so letting go always saves where it stands.
var _lifted := false

var _tip: PanelContainer
var _icon: TextureRect
var _caption: Label
var _grips: Control
var _points := PackedVector2Array()
var _hot := Vector2.ZERO

func setup(controller) -> void:
    desk = controller
    _available = not Platform.trial() and ClassDB.class_exists(MODEL)
    if _available: Config.watch(self, ["desktop.spatial"], _refresh_capture)
    layer = 12
    _grips = U.layer(self)
    _grips.draw.connect(_draw_grips)
    U.watch_draw(_grips)
    _tip = U.sheet(self, IDLE, U.R_CONTROL, U.MD, U.SNUG)
    _tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var row := U.row(_tip, U.SM)
    _icon = U.glyph(row, "move", U.ICON_MD, U.SUN)
    _caption = U.txt(row, "", U.CAPTION, U.WHITE)
    hide()


func _refresh_capture() -> void:
    if not _capture: return
    _capture.preferences(
        Config.number("desktop.spatial", "drag_threshold_px", 5., 1., 24.),
        Config.number("desktop.spatial", "turn_degrees_per_px", .3, .01, 2.),
        Config.number("desktop.spatial", "tilt_degrees_per_px", .125, .01, 2.),
        Config.number("desktop.spatial", "scroll_depth_factor", 1.09, 1.01, 1.5))


func busy() -> bool:
    return _capture != null or not _lift.is_empty()


func cancel() -> void:
    if _capture:
        var screen: Surface = desk.screens.get(_capture.slot())
        var original: Transform3D = _capture.cancel()
        _capture = null
        if is_instance_valid(screen): screen.global_transform = original
    _lift = {}
    _lifted = false
    hide()


func clear() -> void:
    cancel()


## Start a drag on a window a board or display shows. Nothing changes
## until the pointer moves; a tap opens the app.
func lift(event: InputEventMouseButton, id: int, answer: Dictionary) -> void:
    if not _available or busy(): return
    desk.app.stage.footpath.cancel()
    var at: Variant = answer.get("at")
    if not at is Vector3 or not (at as Vector3).is_finite():
        var camera := get_viewport().get_camera_3d()
        at = camera.project_ray_origin(event.position) + camera.project_ray_normal(event.position) * 4.
    _lift = {"id": id, "start": event.position, "at": at}


func _lifting(event: InputEvent) -> bool:
    if event is InputEventKey:
        if event.pressed and event.keycode == KEY_ESCAPE: cancel()
        return true
    if event is InputEventMouseButton:
        if not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
            var id: int = _lift.id
            cancel()
            desk.open_panel(id)
        return true
    if not event is InputEventMouseMotion: return false
    if event.position.distance_to(_lift.start) < Config.number("desktop.spatial", "drag_threshold_px", 5., 1., 24.):
        return true
    var pressed := _lift
    _lift = {}
    if not desk.pop_out(pressed.id, pressed.start, pressed.at): return true
    # The window now stands in the world: carry on as a drag held by its centre.
    var camera := get_viewport().get_camera_3d()
    var screen: Surface = desk.screens[pressed.id]
    var away := screen.global_position - camera.global_position
    if not _begin(screen, MOUSE_BUTTON_LEFT, pressed.start, false, Vector2.ZERO, camera.global_position, away.normalized(), away.length()):
        desk.workspace.places.save_screen(pressed.id)
        return true
    _lifted = true
    return handle(event, {})


func handle(event: InputEvent, hit: Dictionary) -> bool:
    if _lift: return _lifting(event)
    if not busy():
        if not hit or not event is InputEventMouseButton or not event.pressed or not _available:
            return false
        return _press(event, hit)
    var screen: Surface = desk.screens.get(_capture.slot())
    var camera := get_viewport().get_camera_3d()
    if not camera or not is_instance_valid(screen) or not screen.visible:
        cancel()
        return true
    if event is InputEventKey:
        if event.pressed and event.keycode == KEY_ESCAPE: cancel()
        return true
    if event is InputEventMouseMotion:
        _motion(event, screen, camera)
        return true
    if not event is InputEventMouseButton: return false
    var action: int = _capture.button(event.button_index, event.pressed, event.position, event.factor)
    if action == _capture.UPDATE or action == _capture.UPDATE_AND_FINISH:
        _motion(event, screen, camera)
    if action == _capture.FINISH or action == _capture.UPDATE_AND_FINISH:
        _finish(screen, event.position)
    return true


func _press(event: InputEventMouseButton, hit: Dictionary) -> bool:
    if not hit.has("id") or not hit.has("distance"): return false
    var camera := get_viewport().get_camera_3d()
    var screen: Surface = desk.screens.get(hit.id)
    if not camera or not is_instance_valid(screen) or not screen.visible: return false
    var at := event.position
    var edge := Vector2.ZERO
    if event.button_index == MOUSE_BUTTON_LEFT:
        edge = _edge_at(_project(camera, screen), at)
    if not _begin(screen, event.button_index, at, event.shift_pressed, edge,
        camera.project_ray_origin(at), camera.project_ray_normal(at), float(hit.distance)):
        return false
    desk.app.stage.footpath.cancel()
    desk.app.stage.velocity = Vector2.ZERO
    return true


func _begin(screen: Surface, button: MouseButton, at: Vector2, shift: bool, edge: Vector2,
        origin: Vector3, direction: Vector3, distance: float) -> bool:
    var capture = ClassDB.instantiate(MODEL)
    if not capture.begin(screen.id, button, at, shift, {
        "pose": screen.global_transform, "aperture": screen.aperture, "edge": edge,
        "camera": get_viewport().get_camera_3d().global_transform, "origin": origin,
        "direction": direction, "distance": distance,
    }):
        return false
    _capture = capture
    _pose = screen.global_transform
    _refresh_capture()
    return true


func _finish(screen: Surface, point: Vector2) -> void:
    var capture = _capture
    var id: int = capture.slot()
    var editing: bool = desk.mode == desk.Mode.EDIT
    var carried: bool = not editing and not capture.turning() and capture.edge() == Vector2.ZERO
    var lifted := _lifted
    var result: int = capture.finish(screen.global_transform, editing)
    _capture = null
    _lifted = false
    hide()
    desk.selected = id
    if carried and result != capture.OPEN and result != capture.PICK:
        # Over a board or display, the window moves there: one window, no copy.
        var shown: Dictionary = desk.app.screen_drop(point, {"window": id}, true)
        if shown.has("error"): desk.app.toast(shown.error, "help")
        elif shown:
            screen.global_transform = _pose
            if desk.workspace and (result == capture.SAVE or lifted): desk.workspace.places.save_screen(id)
            return
    if result == capture.OPEN:
        desk.open_panel(id)
    elif result == capture.PICK:
        desk.pick_window(id)
    elif lifted or result == capture.PLACE or result == capture.FIT or result == capture.SAVE:
        screen.placed = true
        if result == capture.FIT: desk.layout.fit_if_clipped(screen)
        if (lifted or result == capture.SAVE) and desk.workspace: desk.workspace.places.save_screen(id)


func turn_label() -> String:
    if not _capture or not _capture.turning(): return ""
    var degrees := int(_capture.degrees())
    if _capture.tilting():
        if not degrees: return "Level   0°"
        return "Tilt   %d° %s" % [absi(degrees), "down" if degrees > 0 else "up"]
    if not degrees: return "Turn   0°"
    return "Turn   %d° %s" % [absi(degrees), "right" if degrees > 0 else "left"]


func _motion(event: InputEventMouse, screen: Surface, camera: Camera3D) -> void:
    var at = _capture.sample(event.position, event is InputEventMouseMotion, event.shift_pressed,
        get_viewport().get_visible_rect().size)
    if at == null: return
    var edge: Vector2 = _capture.edge()
    var pose
    var words := ""
    if _capture.turning():
        pose = _capture.pose(Vector3.ZERO)
        var hint := L10n.text("    ·    Release Shift to turn") if _capture.tilting() else L10n.text("    ·    Shift to tilt")
        words = turn_label() + hint + L10n.text("    ·    Esc to cancel")
    elif edge != Vector2.ZERO:
        pose = _capture.resize(camera.project_ray_origin(at), camera.project_ray_normal(at),
            screen.aperture, screen.stretch_content)
        if pose != null and desk.mode == desk.Mode.EDIT:
            pose = desk.layout.clear_cap(screen.aperture, pose)
    else:
        pose = _capture.pose(camera.project_position(at, _capture.depth()))
        words = L10n.text("Scroll for depth    ·    Esc to cancel")
        if desk.mode != desk.Mode.EDIT:
            var target: Dictionary = desk.app.screen_drop(at, {"window": _capture.slot()}, false)
            if target.has("title"): words = str(target.title) + "    ·    " + str(target.get("note", L10n.text("Esc to cancel")))
    if pose != null: _place(screen, camera, pose)
    if desk.mode != desk.Mode.EDIT:
        if edge != Vector2.ZERO: words = screen.size_label() + L10n.text("    ·    Esc to cancel")
        _display(_project(camera, screen), edge, words)


func nudge(id: int, direction: Vector2) -> void:
    if busy() or not _available: return
    var screen: Surface = desk.screens.get(id)
    if not is_instance_valid(screen) or not screen.visible: return
    var camera := get_viewport().get_camera_3d()
    if not camera: return
    var center := camera.unproject_position(screen.global_position)
    var distance := Config.number("desktop.spatial", "nudge_px", 48., 8., 160.)
    var point: Vector2 = ClassDB.class_call_static(MODEL, &"nudge", center, direction, distance, get_viewport().get_visible_rect())
    var pose := screen.global_transform
    pose.origin = camera.project_position(point, -camera.to_local(pose.origin).z)
    _place(screen, camera, pose)
    desk.workspace.places.save_screen(id)


func _place(screen: Surface, camera: Camera3D, pose: Transform3D) -> void:
    var stage = desk.app.stage
    var altitude := 0.
    if stage.has_method("altitude"):
        altitude = stage.altitude(Vector2(pose.origin.x, pose.origin.z))
    var accepted = ClassDB.class_call_static(MODEL, &"placement", pose, screen.aperture,
        camera.global_transform, camera.near, altitude)
    if accepted != null: screen.global_transform = accepted


func _project(camera: Camera3D, screen: Surface) -> PackedVector2Array:
    var points := PackedVector2Array()
    if not _available: return points
    var corners: PackedVector3Array = ClassDB.class_call_static(MODEL, &"corners", screen.global_transform, screen.aperture)
    for world: Vector3 in corners:
        if camera.is_position_behind(world): return PackedVector2Array()
        points.append(camera.unproject_position(world))
    return points


func _edge_at(points: PackedVector2Array, at: Vector2) -> Vector2:
    if not points: return Vector2.ZERO
    var handle := Config.number("desktop.spatial", "resize_handle_px", 12., 4., 32.)
    return ClassDB.class_call_static(MODEL, &"edge_at", points, at, handle)


func editor_handles(camera: Camera3D, screen: Surface) -> void:
    if not _available: return
    var points := _project(camera, screen)
    var edge: Vector2 = _capture.edge() if _capture else _edge_at(points, get_viewport().get_mouse_position())
    if _points != points or _hot != edge:
        _points = points
        _hot = edge
        _grips.queue_redraw()
    _tip.hide()
    show()

func edge_hit(camera: Camera3D, screen: Surface, point: Vector2) -> Dictionary:
    if _edge_at(_project(camera,screen),point) == Vector2.ZERO: return {}
    return screen.ray(camera.project_ray_origin(point), camera.project_ray_normal(point), true, true)

func hover(hit: Dictionary, point: Vector2) -> void:
    if busy(): return
    if not hit or not _available:
        hide()
        return
    var screen: Surface = desk.screens[hit.id]
    var points := _project(get_viewport().get_camera_3d(), screen)
    var edge := _edge_at(points, point)
    var words := L10n.text("Click to open    ·    Drag to move    ·    Right-drag to turn    ·    Shift to tilt")
    if edge != Vector2.ZERO:
        words = L10n.text("Drag to resize")
    _display(points, edge, words)

func _display(points: PackedVector2Array, edge: Vector2, words: String) -> void:
    if not points:
        hide()
        return
    if _points != points or _hot != edge:
        _points = points
        _hot = edge
        _grips.queue_redraw()
    if _caption.text != words:
        var turning: bool = _capture != null and _capture.turning()
        U.glyph_icon(_icon, ("tilt_axis" if _capture.tilting() else "turn_axis") if turning else "move", U.SUN)
        _caption.text = words
        _tip.reset_size()
    var box := Rect2(points[0], Vector2.ZERO)
    for p in points: box = box.expand(p)
    var size := get_viewport().get_visible_rect().size
    var x := clampf(box.get_center().x - _tip.size.x * .5, 12., size.x - _tip.size.x - 12.)
    var y := box.position.y - _tip.size.y - 14.
    if y < 12.: y = box.end.y + 14.
    _tip.visible = y >= 12. and y + _tip.size.y < size.y - 12.
    _tip.position = Vector2(x, y).round()
    show()

## A caption beside the pointer while a window is dragged by its title over
## the island: where it can go. Empty words hide it.
func say(point: Vector2, words: String, icon := "move") -> void:
    if busy(): return
    if not words:
        hide()
        return
    _points = PackedVector2Array()
    _grips.queue_redraw()
    if _caption.text != words:
        U.glyph_icon(_icon, icon, U.SUN)
        _caption.text = words
        _tip.reset_size()
    var size := get_viewport().get_visible_rect().size
    var gap := U.px(U.MD)
    var at := (point + Vector2(gap, gap)).clamp(Vector2.ZERO, (size - _tip.size).max(Vector2.ZERO))
    _tip.position = at.round()
    _tip.visible = true
    show()

func _draw_grips() -> void:
    for i in _points.size():
        var active := _hot.dot(CORNERS[i]) >= 1.
        var radius := 6. if active else 4.5
        _grips.draw_circle(_points[i], radius + 2., U.color(IDLE), true, -1., true)
        _grips.draw_circle(_points[i], radius, U.color(&"desktop.monitor_handle_active" if active else &"desktop.monitor_handle"), true, -1., true)
