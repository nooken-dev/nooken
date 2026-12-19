extends CanvasLayer
## Walking-view gestures never send a native click. A tap opens the app,
## a drag changes its world pose, and both paths own the original release.
const U = preload("res://ui/paint.gd")
const Surface = preload("res://desktop/monitor_surface.gd")
const Config = preload("res://config/game_config.gd")
const CORNERS := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
const IDLE := &"desktop.monitor_gesture_chip"

var desk
var _id := -1
var _button := MOUSE_BUTTON_NONE
var _drag := false
var _start := Vector2.ZERO
var _last := Vector2.ZERO
var _pose := Transform3D.IDENTITY
var _grab := Vector3.ZERO
var _aperture := Vector2.ZERO
var _frame := Vector2.ZERO
var _frame_density := 0.
var _resize_density := 0.
var _depth := 0.
var _edge := Vector2.ZERO
var _angles := Vector3.ZERO
var _initial_yaw := 0.
var _tilting := false

var _tip: PanelContainer
var _icon: TextureRect
var _caption: Label
var _grips: Control
var _points := PackedVector2Array()
var _hot := Vector2.ZERO

func setup(controller) -> void:
    desk = controller
    layer = 12
    _grips = U.layer(self)
    _grips.draw.connect(_draw_grips)
    U.watch_draw(_grips)
    _tip = U.sheet(self, IDLE, 16, 13, 6, 3)
    _tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var row := U.row(_tip, 8)
    _icon = U.glyph(row, "move", 19., U.SUN)
    _caption = U.txt(row, "", 15, U.WHITE, 850)
    hide()

func busy() -> bool:
    return _id >= 0

func cancel() -> void:
    if busy() and desk.screens.has(_id):
        _restore(desk.screens[_id])
    _release()

func clear() -> void:
    cancel()

func _restore(screen: Surface) -> void:
    screen.global_transform = _pose
    screen.set_frame(_frame, _frame_density)

func _release() -> void:
    _id = -1
    _button = MOUSE_BUTTON_NONE
    _drag = false
    hide()

func handle(event: InputEvent, hit: Dictionary) -> bool:
    if not busy():
        if not hit or not event is InputEventMouseButton or not event.pressed:
            return false
        if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
            return false
        _press(event, hit)
        return true
    if not desk.screens.has(_id) or not desk.screens[_id].visible:
        cancel()
        return true
    if event is InputEventKey:
        if event.pressed and event.keycode == KEY_ESCAPE:
            cancel()
        return true
    if event is InputEventMouseMotion:
        _motion(event)
        return true
    if not event is InputEventMouseButton:
        return false
    if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
        if _button == MOUSE_BUTTON_LEFT and _edge == Vector2.ZERO:
            var direction := 1. if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1.
            var step := Config.number("desktop.spatial", "scroll_depth_factor", 1.09, 1.01, 1.5)
            _depth = clampf(_depth * pow(step, direction * event.factor), .7, 60.)
            _drag = true
            _motion(event)
    elif not event.pressed and event.button_index == _button:
        # Include a final coalesced movement, but keep the displayed pose
        # if the user releases a modifier before the mouse button.
        if event.position != _last: _motion(event)
        var id := _id
        var tap := not _drag
        var pick := _button == MOUSE_BUTTON_RIGHT
        var screen: Surface = desk.screens[id]
        var changed := screen.frame != _frame or screen.frame_density != _frame_density \
            or not screen.global_transform.is_equal_approx(_pose)
        _release()
        desk.selected = id
        if desk.mode == desk.Mode.EDIT:
            # Arrange owns its transaction until Done. Tapping a panel
            # selects it without sending a click or changing modes.
            if not tap and changed:
                screen.placed = true
                if _edge != Vector2.ZERO: desk.layout.fit_if_clipped(screen)
            return true
        if not tap and changed:
            screen.placed = true
            if desk.workspace: desk.workspace.places.save_screen(id)
        if tap:
            if pick: desk.pick_window(id)
            else: desk.open_panel(id)
    return true

func _press(event: InputEventMouseButton, hit: Dictionary) -> void:
    desk.app.stage.footpath.cancel()
    desk.app.stage.velocity = Vector2.ZERO
    var camera := get_viewport().get_camera_3d()
    _id = hit.id
    _button = event.button_index
    _start = event.position
    _last = _start
    var screen: Surface = desk.screens[_id]
    _pose = screen.global_transform
    _aperture = screen.aperture
    _frame = screen.frame
    _frame_density = screen.frame_density
    _grab = camera.project_ray_origin(_start) + camera.project_ray_normal(_start) * float(hit.distance)
    _depth = -camera.to_local(_grab).z
    _edge = Vector2.ZERO
    if _button == MOUSE_BUTTON_RIGHT:
        _angles = Surface.upright_angles(_pose.basis)
        _initial_yaw = _angles.y
        _tilting = event.shift_pressed
    else:
        _edge = _edge_at(_project(camera, screen), _start)
        if _edge == Vector2.ZERO: return
        var target = _resize_point(camera, _start)
        if target == null:
            _edge = Vector2.ZERO
            return
        _grab = target
        _resize_density = _frame_density
        if _resize_density == 0.:
            _resize_density = screen.region.size.y / screen.content.y if screen.region.has_area() else Surface.PIXELS_PER_METRE

func turn_label() -> String:
    if not _drag or _button != MOUSE_BUTTON_RIGHT: return ""
    if _tilting:
        var degrees := roundi(rad_to_deg(_angles.x))
        if not degrees: return "Level   0°"
        return "Tilt   %d° %s" % [absi(degrees), "down" if degrees > 0 else "up"]
    var degrees := roundi(rad_to_deg(_angles.y - _initial_yaw))
    if not degrees: return "Turn   0°"
    return "Turn   %d° %s" % [absi(degrees), "right" if degrees > 0 else "left"]

func _motion(event: InputEventMouse) -> void:
    var previous := _last if _drag else _start
    _last = event.position
    if not _drag and event.position.distance_to(_start) < Config.number("desktop.spatial", "drag_threshold_px", 5., 1., 24.):
        return
    _drag = true
    var screen: Surface = desk.screens[_id]
    var camera := get_viewport().get_camera_3d()
    var at := event.position.clamp(Vector2.ZERO, get_viewport().get_visible_rect().size)
    var pose := _pose
    var words := ""
    if _button == MOUSE_BUTTON_RIGHT:
        # Accumulate just the active axis. Changing Shift mid-drag must
        # never replay the distance already travelled on the other axis.
        var motion := event.position - previous
        if event is InputEventMouseMotion or previous == _start: _tilting = event.shift_pressed
        if _tilting:
            var rate := deg_to_rad(Config.number("desktop.spatial", "tilt_degrees_per_px", .125, .01, 2.))
            _angles.x = clampf(_angles.x + motion.y * rate, -Surface.MAX_TILT, Surface.MAX_TILT)
        else:
            _angles.y += motion.x * deg_to_rad(Config.number("desktop.spatial", "turn_degrees_per_px", .3, .01, 2.))
        pose.basis = Basis.from_euler(_angles) * Basis.from_scale(_pose.basis.get_scale())
        words = turn_label() + ("    ·    Release Shift to turn" if _tilting else "    ·    Shift to tilt") + "    ·    Esc to cancel"
    elif _edge != Vector2.ZERO:
        _resize(screen, camera, at)
        if desk.mode != desk.Mode.EDIT: _display(_project(camera, screen), _edge, screen.size_label() + "    ·    Esc to cancel")
        return
    else:
        # Keep the exact point grabbed under the mouse at every depth.
        pose.origin = camera.project_position(at, _depth) + (_pose.origin - _grab)
        words = "Scroll for depth    ·    Esc to cancel"
    _place(screen, camera, pose, screen.aperture)
    if desk.mode != desk.Mode.EDIT: _display(_project(camera, screen), _edge, words)

func _resize_point(camera: Camera3D, at: Vector2) -> Variant:
    var plane := Plane(_pose.basis.z.normalized(), _pose.origin)
    return plane.intersects_ray(camera.project_ray_origin(at), camera.project_ray_normal(at))

func _resize(screen: Surface, camera: Camera3D, at: Vector2) -> void:
    var target = _resize_point(camera, at)
    if target == null: return
    var offset: Vector3 = _pose.basis.inverse() * (target - _grab)
    var nominal := Surface.SIZE / Vector2(_pose.basis.x.length(), _pose.basis.y.length())
    var aperture := (_aperture + Vector2(offset.x, offset.y) * _edge).clamp(
        (nominal * Surface.MIN_SCALE).min(_aperture), (nominal * Surface.MAX_SCALE).max(_aperture))
    if aperture.is_equal_approx(_aperture):
        _restore(screen)
        return
    # Move the center by half of the change on the grabbed axes so the
    # opposite edge or corner stays in place.
    var shift := (aperture - _aperture) * _edge * .5
    var pose := _pose
    pose.origin += pose.basis * Vector3(shift.x, shift.y, 0.)
    if desk.mode == desk.Mode.EDIT:
        pose = desk.layout.clear_cap(aperture, pose)
    if _place(screen, camera, pose, aperture):
        screen.set_frame(aperture, _resize_density)

# A keyboard nudge uses camera axes, preserves depth and shares all the
# near-plane, floor and readability constraints of a pointer drag.
func nudge(id: int, direction: Vector2) -> void:
    if busy() or not desk.screens.has(id) or not desk.screens[id].visible: return
    var screen: Surface = desk.screens[id]
    var camera := get_viewport().get_camera_3d()
    var center := camera.unproject_position(screen.global_position)
    var area := get_viewport().get_visible_rect().grow(-32.)
    var distance := Config.number("desktop.spatial", "nudge_px", 48., 8., 160.)
    var point := (center + direction * distance).clamp(area.position,area.end)
    var pose := screen.global_transform
    pose.origin = camera.project_position(point,-camera.to_local(pose.origin).z)
    _place(screen, camera, pose, screen.aperture)
    desk.workspace.places.save_screen(id)


func _place(screen: Surface, camera: Camera3D, pose: Transform3D, aperture: Vector2) -> bool:
    # The case remains grabbable through a full turn. Only the floor
    # and the camera's near plane constrain the physical frame.
    var extent := _extent(aperture)
    var floor_height := .025
    var stage = desk.app.stage
    if stage.has_method("altitude"):
        floor_height += stage.altitude(Vector2(pose.origin.x, pose.origin.z))
    pose.origin.y = maxf(pose.origin.y, floor_height + absf(pose.basis.x.y) * extent.x + absf(pose.basis.y.y) * extent.y)
    var depth := -camera.to_local(pose.origin).z
    var span := (camera.global_basis.inverse() * pose.basis)
    var nearest := depth - absf(span.x.z) * extent.x - absf(span.y.z) * extent.y
    if nearest <= maxf(.25, camera.near): return false
    screen.global_transform = pose
    return true

func _extent(aperture: Vector2) -> Vector2:
    return aperture * .5 + Vector2.ONE * Surface.RIM * .6

func _project(camera: Camera3D, screen: Surface) -> PackedVector2Array:
    var extent := _extent(screen.aperture)
    var points := PackedVector2Array()
    for corner: Vector2 in CORNERS:
        var world := screen.to_global(Vector3(corner.x * extent.x, corner.y * extent.y, 0.))
        if camera.is_position_behind(world):return PackedVector2Array()
        points.append(camera.unproject_position(world))
    return points

func _edge_at(points: PackedVector2Array, at: Vector2) -> Vector2:
    if not points:return Vector2.ZERO
    # The hit target stays easy to grab at any angle. Cap it for very
    # small panels so there is always a draggable centre.
    var handle := Config.number("desktop.spatial", "resize_handle_px", 12., 4., 32.)
    var nearest := handle
    var edge := Vector2.ZERO
    for i in 4:
        var start := points[i]
        var end := points[(i + 1) % 4]
        var opposite := points[(i + 2) % 4]
        var width := start.distance_to(end)
        var thickness := absf((end - start).normalized().cross(opposite - start))
        var limit := minf(handle, thickness * .22)
        if at.distance_to(start) < minf(limit * 1.55, width * .34):
            return CORNERS[i]
        var distance := at.distance_to(Geometry2D.get_closest_point_to_segment(at, start, end))
        if distance < limit and distance < nearest:
            nearest = distance
            edge = (CORNERS[i] + CORNERS[(i + 1) % 4]) * .5
    return edge

func editor_handles(camera: Camera3D, screen: Surface) -> void:
    var points := _project(camera, screen)
    var edge := _edge if busy() else _edge_at(points, get_viewport().get_mouse_position())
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
    if not hit:
        hide()
        return
    var screen: Surface = desk.screens[hit.id]
    var points := _project(get_viewport().get_camera_3d(), screen)
    var edge := _edge_at(points, point)
    var words := "Click to open    ·    Drag to move    ·    Right-drag to turn    ·    Shift to tilt"
    if edge != Vector2.ZERO:
        words = "Drag to resize"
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
        var turning := _button == MOUSE_BUTTON_RIGHT and _drag
        U.glyph_icon(_icon, ("tilt_axis" if _tilting else "turn_axis") if turning else "move", U.SUN)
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

func _draw_grips() -> void:
    for i in _points.size():
        var active := _hot.dot(CORNERS[i]) >= 1.
        var radius := 6. if active else 4.5
        _grips.draw_circle(_points[i], radius + 2., U.color(IDLE), true, -1., true)
        _grips.draw_circle(_points[i], radius, U.color(&"desktop.monitor_handle_active" if active else &"desktop.monitor_handle"), true, -1., true)
