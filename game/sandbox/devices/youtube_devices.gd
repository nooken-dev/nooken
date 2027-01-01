extends Node3D
## One world device per hosted browser window on YouTube. The browser keeps
## its own tabs, process, profile and compositor seat throughout placement.
const Prop := preload("res://sandbox/devices/youtube_prop.gd")
const Feed := preload("res://sandbox/devices/screen_feed.gd")
const Navigation := preload("res://sandbox/navigation.gd")
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const QUERY_MS := 350
const SITE_GRACE_MS := 2500
const FOOTPRINT_LIMIT := 8
# Separate the frame, headset, legs and tray so gaps stay walkable.
const GRIPS := [
    AABB(Vector3(-1.53, 1.08, -.26), Vector3(3.06, 2.08, .71)),
    AABB(Vector3(1.32, 1.37, -.32), Vector3(.95, 1.1, .88)),
    AABB(Vector3(-1.43, .13, -.95), Vector3(2.86, 1.02, 1.64)),
    AABB(Vector3(1.27, .14, .11), Vector3(1.52, 1.04, 1.43)),
    AABB(Vector3(-2.12, .015, -1.01), Vector3(4.91, .10, 2.66)),
]

var _scene
var _props: Dictionary[int, Prop] = {}
var _screens: Dictionary[int, Feed] = {}
var _poses: Dictionary[int, Transform3D] = {}
var _query_at: Dictionary[int, int] = {}
var _seen_at: Dictionary[int, int] = {}
var _selected := -1
var _hover := -1
var _pointer := Vector2i.ZERO
var _drag := -1
var _drag_offset := Vector3.ZERO
var _drag_press := Vector2.ZERO
var _rotate_drag := false
var _placing := false
var _initial := Transform3D.IDENTITY
var _tools: PanelContainer
var _move: Button
var _turn: Button
var _browser: Button
var _footprints := PackedVector4Array()


func setup(scene) -> void:
    _scene = scene
    name = "YouTubeDevices"
    _tools = Enamel.sheet(scene.hud, U.SM, U.XS)
    _tools.name = "YouTubeDeviceControls"
    var row := U.row(_tools, U.XS)
    _move = _button(row, "MoveDevice", "Move", "move", _place)
    _turn = _button(row, "RotateDevice", "Rotate", "rotate", _turn_once)
    _browser = _button(row, "OpenBrowser", "Browser", "paint", _open_browser)
    _sync_labels()
    _tools.hide()
    scene.desktop.host.browser_window.connect(_browser_window)
    scene.desktop.host.window_released.connect(_window_released)
    set_process(false)


func _button(row: HBoxContainer, key: String, text: String, icon: String, action: Callable) -> Button:
    var button := Enamel.button(U.secondary(row, L10n.text(text), action, icon, U.COMPACT))
    button.name = key
    return button


func _notification(what: int) -> void:
    if what == NOTIFICATION_TRANSLATION_CHANGED and _tools: _sync_labels()


func _sync_labels() -> void:
    _move.text = L10n.text("Place device") if _placing else L10n.text("Move")
    _turn.text = L10n.text("Rotate")
    _browser.text = L10n.text("Browser")
    _move.accessibility_name = L10n.text("Place device") if _placing else L10n.text("Move device")
    _turn.accessibility_name = L10n.text("Rotate device")
    _browser.accessibility_name = L10n.text("Open browser")
    _move.tooltip_text = L10n.text("Choose a spot or use arrows. Enter places it. Esc cancels.") if _placing else _move.accessibility_name
    _turn.tooltip_text = _turn.accessibility_name
    _browser.tooltip_text = _browser.accessibility_name


func _browser_window(slot: int, info: Dictionary) -> void:
    if info.get("state") != "live" or info.get("suspended", false): return
    var now := Time.get_ticks_msec()
    if now < _query_at.get(slot, 0): return
    _query_at[slot] = now + QUERY_MS
    var site: Dictionary = _scene.desktop.host.feeds._call("browser_site", slot)
    if site.get("youtube", false):
        _seen_at[slot] = now
        present_site(slot, true)
    elif site.has("youtube") or now - _seen_at.get(slot, now) > SITE_GRACE_MS:
        present_site(slot, false)


func present_site(slot: int, youtube: bool) -> void:
    if youtube == _props.has(slot): return
    if not youtube:
        _remove(slot)
        return
    var prop := Prop.new()
    prop.name = "YouTubeDevice%d" % slot
    add_child(prop)
    prop.transform = _poses.get(slot, _spawn_pose())
    var screen := Feed.new()
    screen.setup(Prop.SCREEN_SIZE)
    prop.screen.add_child(screen)
    _props[slot] = prop
    _screens[slot] = screen
    _scene.desktop.set_device(slot, true)
    var window = _scene.desktop.frame("app%d" % slot)
    if window and window.workspace == _scene.desktop.workspace and not window.minimized:
        _select(slot)
    set_process(true)


func _spawn_pose() -> Transform3D:
    var camera: Camera3D = _scene.camera
    var area: Rect2 = _scene.desktop.room()
    var point := area.position + area.size * Vector2(.68, .65)
    var position := _ground(point)
    var face := camera.global_basis.z.slide(Vector3.UP)
    var bearing := atan2(face.x, face.z) - .16
    # Keep a second browser screen beside the first in the current view.
    for prop: Prop in _props.values():
        if prop.position.distance_to(position) < 4.35:
            position += camera.global_basis.x.slide(Vector3.UP).normalized() * 4.7
    var pose := Transform3D(Basis(Vector3.UP, bearing), position)
    if _props.is_empty():
        # Leave room around the prop and for its contextual controls. Fit
        # the actual projection so compact windows do not crop the badge.
        var bounds := Rect2(point, Vector2.ZERO)
        for grip: AABB in GRIPS:
            for corner in 8:
                bounds = bounds.expand(camera.unproject_position(pose * grip.get_endpoint(corner)))
        area = area.grow(-U.px(U.SM))
        area.size.y -= U.px(U.COMPACT)
        var edge := area.end - bounds.size
        var fitted := Vector2(clampf(bounds.position.x, area.position.x, maxf(area.position.x, edge.x)),
            clampf(bounds.position.y, area.position.y, maxf(area.position.y, edge.y)))
        pose.origin += _ground(point + fitted - bounds.position) - _ground(point)
    return pose


func _window_released(slot: int) -> void:
    if _props.has(slot): _remove(slot, false)
    _query_at.erase(slot)
    _poses.erase(slot)
    _seen_at.erase(slot)


func _remove(slot: int, restore := true) -> void:
    if _drag == slot and _placing: cancel_edit()
    if _drag == slot: _drag = -1
    if _selected == slot: _select(-1)
    if _hover == slot: clear_hover()
    var prop := _props[slot]
    if restore: _poses[slot] = prop.transform
    prop.hide()
    prop.queue_free()
    _props.erase(slot)
    _screens.erase(slot)
    if restore: _scene.desktop.set_device(slot, false)
    if _props.is_empty():
        _update_footprints(PackedVector4Array())
        set_process(false)


func _process(_delta: float) -> void:
    var desk = _scene.desktop
    var footprints := PackedVector4Array()
    for slot: int in _props:
        var prop := _props[slot]
        var window = desk.frame("app%d" % slot)
        prop.visible = window != null and not window.minimized and window.workspace == desk.workspace
        if not prop.visible:
            if _selected == slot:
                cancel_edit()
                _select(-1)
            continue
        var info: Dictionary = desk.host.feeds.info(slot)
        _screens[slot].present(info, desk.host.feeds.texture(slot))
        if footprints.size() < FOOTPRINT_LIMIT:
            var right := prop.basis.x
            footprints.append(Vector4(prop.position.x, prop.position.z, right.x, right.z))
    _update_footprints(footprints)
    _tools.visible = _selected >= 0 and not _scene.panel
    if _tools.visible:
        var room: Rect2 = desk.room()
        var extent := _tools.get_combined_minimum_size()
        _tools.size = extent
        _tools.position = Vector2(room.get_center().x - extent.x * .5, room.end.y - extent.y).round()


func _update_footprints(footprints: PackedVector4Array) -> void:
    if footprints == _footprints: return
    _footprints = footprints
    _scene.set_device_footprints(footprints)


func _select(slot: int) -> void:
    if _selected == slot: return
    if _props.has(_selected): _props[_selected].set_selected(false)
    _selected = slot
    if _props.has(slot): _props[slot].set_selected(true)
    else: _tools.hide()


func _turn_once() -> void:
    var prop := _props.get(_selected) as Prop
    if prop: prop.rotation.y = wrapf(prop.rotation.y + PI / 6., -PI, PI)


func _open_browser() -> void:
    if _selected < 0: return
    cancel_edit()
    _scene.desktop.focus("app%d" % _selected)
    _select(-1)


func _place() -> void:
    if _placing:
        _finish_drag()
        return
    if not _props.has(_selected): return
    _scene.desktop.release_focus()
    _scene.navigation.cancel()
    _drag = _selected
    _initial = _props[_drag].transform
    _placing = true
    _sync_labels()


func cancel_edit() -> void:
    if _drag >= 0 and _props.has(_drag): _props[_drag].transform = _initial
    _finish_drag()


func _finish_drag() -> void:
    _drag = -1
    _rotate_drag = false
    if not _placing: return
    _placing = false
    _sync_labels()


func _ground(point: Vector2) -> Vector3:
    var camera: Camera3D = _scene.camera
    return Navigation.GROUND.intersects_ray(camera.project_ray_origin(point), camera.project_ray_normal(point))


func _start_drag(slot: int, event: InputEventMouseButton) -> void:
    _scene.desktop.release_focus()
    _scene.navigation.cancel()
    _drag = slot
    var prop := _props[slot]
    _initial = prop.transform
    _drag_offset = prop.position - _ground(event.position)
    _drag_press = event.position
    _rotate_drag = event.shift_pressed


func _drag_motion(point: Vector2) -> void:
    var prop := _props[_drag]
    if _rotate_drag:
        var bearing := _initial.basis.get_euler().y
        var camera: Camera3D = _scene.camera
        var travel := (point.x - _drag_press.x) / camera.get_viewport().get_visible_rect().size.y
        prop.rotation.y = wrapf(bearing + travel * TAU, -PI, PI)
    else:
        prop.position = _ground(point) + _drag_offset


func _placement_key(event: InputEventKey) -> bool:
    var key := event.keycode if event.keycode else event.physical_keycode
    if key == KEY_ESCAPE:
        if event.pressed: cancel_edit()
        return true
    if not _placing or key not in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_ENTER, KEY_KP_ENTER]: return false
    if not event.pressed: return true
    if key in [KEY_ENTER, KEY_KP_ENTER]: _finish_drag()
    else:
        var right: Vector3 = _scene.camera.global_basis.x.slide(Vector3.UP).normalized()
        var forward := Vector3.UP.cross(right)
        var axes := {KEY_LEFT:-right, KEY_RIGHT:right, KEY_UP:forward, KEY_DOWN:-forward}
        _props[_drag].position += axes[key] * .35
    return true


func captured(event: InputEvent) -> bool:
    if _drag >= 0:
        if event is InputEventKey: return _placement_key(event)
        if _placing: return false
        if event is InputEventMouseMotion: _drag_motion(event.position)
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
            _finish_drag()
        return event is InputEventMouse or event is InputEventGesture
    if not event is InputEventMouse: return false
    for slot: int in _props:
        if not _scene.desktop.host.has_capture(slot) or not _scene.desktop.frame("app%d" % slot).in_world: continue
        var pixel = _project_pixel(_screens[slot], event.position, true)
        if pixel != null: _pointer = pixel
        _scene.desktop.host.pointer(slot, event, _pointer, event.position)
        return true
    return false


func clear_hover() -> void:
    if _hover < 0: return
    var feeds = _scene.desktop.host.feeds
    if feeds.cursor.slot == _hover: feeds.cursor.leave()
    _hover = -1


func pointer(event: InputEvent) -> bool:
    if not event is InputEventMouse and not event is InputEventPanGesture: return false
    if _placing:
        if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
            _props[_drag].position = _ground(event.position)
            _finish_drag()
            return true
        return false
    if _props.is_empty(): return false
    # Right and middle remain camera gestures, including over the case.
    if event is InputEventMouseButton and event.button_index not in [
            MOUSE_BUTTON_LEFT, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
            MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]: return false
    var target := _hit(event.position)
    var slot: int = target.get("slot", -1)
    if slot < 0:
        clear_hover()
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed: _select(-1)
        return false
    var pixel: Variant = target.get("pixel")
    var host = _scene.desktop.host
    if event is InputEventMouseMotion:
        if pixel == null:
            clear_hover()
        else:
            if _hover != slot: clear_hover()
            _hover = slot
            if host.feeds.active == slot: host.pointer(slot, event, pixel, event.position)
            else: host.feeds.cursor.hover(slot, pixel)
        return false
    if event is InputEventMouseButton and not event.pressed: return false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _select(slot)
        if pixel == null or event.shift_pressed:
            _start_drag(slot, event)
            return true
    if pixel == null: return false
    _scene.navigation.cancel()
    if not _scene.desktop.focus_device(slot): return true
    if event is InputEventPanGesture:
        host.feeds.scroll(slot, event, pixel, event.delta)
    else:
        _pointer = pixel
        host.pointer(slot, event, pixel, event.position)
    return true


func _project_pixel(screen: Feed, point: Vector2, clamp_to_screen := false) -> Variant:
    var camera: Camera3D = _scene.camera
    var hit: Variant = screen.intersection(camera.project_ray_origin(point), camera.project_ray_normal(point))
    if hit == null: return null
    return screen.pixel_at(hit, clamp_to_screen)


func _hit(point: Vector2) -> Dictionary:
    var camera: Camera3D = _scene.camera
    var origin := camera.project_ray_origin(point)
    var ray := camera.project_ray_normal(point)
    var nearest := INF
    var target := {}
    for slot: int in _props:
        var prop := _props[slot]
        if not prop.visible: continue
        var screen := _screens[slot]
        var hit: Variant = screen.intersection(origin, ray)
        var pixel: Variant = null if hit == null else screen.pixel_at(hit)
        var distance := origin.distance_to(hit) if pixel != null else _grip_distance(prop, origin, ray)
        if distance < nearest:
            nearest = distance
            target = {"slot":slot, "pixel":pixel}
    return target


func _grip_distance(prop: Prop, origin: Vector3, ray: Vector3) -> float:
    var local := prop.global_transform.affine_inverse()
    var at := local * origin
    var direction := local.basis * ray
    var distance := INF
    for grip: AABB in GRIPS:
        var hit: Variant = grip.intersects_ray(at, direction)
        if hit != null: distance = minf(distance, at.distance_to(hit))
    return distance
