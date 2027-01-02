extends Node3D
## One world device per hosted browser window on a supported site. The browser
## keeps its tabs, process, profile and compositor seat throughout placement.
signal playback_sampled(slot: int, playback: Dictionary, video_rect: Rect2)
signal stage_moved(pose: Transform3D)

const Navigation := preload("res://sandbox/navigation.gd")
const YouTube := preload("res://sandbox/devices/projector.gd")
const Hologram := preload("res://sandbox/devices/hologram_stage.gd")
const StageVideo := preload("res://sandbox/band/stage_video.gd")
# Hosted slots are nonnegative. The shared performance has its own placement.
const STAGE := -2
const STAGE_SCALE := .90
const Gmail := preload("res://sandbox/devices/gmail_prop.gd")
const Feed := preload("res://sandbox/devices/screen_feed.gd")
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const QUERY_MS := 350
const SITE_GRACE_MS := 2500
const FOOTPRINT_LIMIT := 8
const DRAG_THRESHOLD := 6.
const MAT_GRIP := AABB(Vector3(-2.12, .015, -1.01), Vector3(4.91, .10, 2.66))
const MODELS := {
    "youtube": {"prop": YouTube, "name": "YouTubeDevice", "aperture": YouTube.PROJECTION_SIZE,
        "grips": YouTube.GRIPS, "scale": .76},
    "gmail": {"prop": Gmail, "name": "GmailDevice", "aperture": Gmail.SCREEN_SIZE, "grips": Gmail.GRIPS},
}


class Device:
    var site: String
    var prop: Node3D
    var screen: Marker3D
    var feed: Feed
    var aperture: Vector2
    var grips: Array


var _scene
var _devices: Dictionary[int, Device] = {}
var _poses: Dictionary[int, Dictionary] = {}
var _query_at: Dictionary[int, int] = {}
var _seen_at: Dictionary[int, int] = {}
var _selected := -1
var _drag := -1
var _drag_offset: Variant
var _drag_press := Vector2.ZERO
var _rotate_drag := false
var _drag_moved := false
var _placing := false
var _initial := Transform3D.IDENTITY
var _tools: PanelContainer
var _move: Button
var _turn: Button
var _browser: Button
var _footprints := PackedVector4Array()


func setup(scene) -> void:
    _scene = scene
    name = "BrowserDevices"
    _tools = Enamel.sheet(scene.hud, U.SM, U.XS)
    _tools.name = "BrowserDeviceControls"
    var row := U.row(_tools, U.XS)
    _move = _button(row, "MoveDevice", "Move", "move", _place)
    _turn = _button(row, "RotateDevice", "Rotate", "rotate", _turn_once)
    _browser = _button(row, "OpenBrowser", "Browser", "paint", _open_browser)
    _sync_labels()
    _tools.hide()
    scene.builder.changed.connect(_present_tools)
    scene.desktop.host.browser_window.connect(_browser_window)
    scene.desktop.host.window_released.connect(_window_released)
    scene.desktop.host.frame_exposed.connect(_frame_exposed)
    scene.desktop.host.screen_off_camera = _screen_off_camera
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
    if info.get("state") != "live": return
    var now := Time.get_ticks_msec()
    if now < _query_at.get(slot, 0): return
    _query_at[slot] = now + QUERY_MS
    var result: Dictionary = _scene.desktop.host.feeds._call("browser_site", slot)
    if result.has("site"):
        var site: String = result.site
        if MODELS.has(site): _seen_at[slot] = now
        present_site(slot, site)
    elif now - _seen_at.get(slot, now) > SITE_GRACE_MS:
        present_site(slot, "")
    if result.has("playback") or result.has("site"):
        var crop := _video_rect(result.get("video_rect"))
        playback_sampled.emit(slot, result.get("playback", {}), crop)


func _video_rect(value: Variant) -> Rect2:
    if not value is Array or value.size() != 4: return Rect2()
    for coordinate: Variant in value:
        if not (coordinate is float or coordinate is int): return Rect2()
    var crop := Rect2(value[0], value[1], value[2], value[3])
    return crop if crop.is_finite() and crop.has_area() and Rect2(0., 0., 1., 1.).encloses(crop) else Rect2()


func place_stage(saved: Variant) -> Hologram:
    var device := Device.new()
    device.site = "hologram"
    var drum := Hologram.new()
    drum.name = "Hologram"
    device.prop = drum
    device.grips = Hologram.GRIPS
    add_child(drum)
    var aperture := StageVideo.APERTURE
    var bottom := StageVideo.BOTTOM - StageVideo.GLOW_HEIGHT * .75
    var plane := AABB(Vector3(-aperture.x * .5, bottom, 0.),
        Vector3(aperture.x, aperture.y + StageVideo.BOTTOM - bottom, .002))
    drum.transform = _spawn_pose(device.grips + [plane], STAGE_SCALE, true)
    if saved is Transform3D and saved.is_finite() and saved.basis.determinant() > 0.:
        drum.transform = saved
    _clamp_device(device)
    _devices[STAGE] = device
    _process(0.)
    return drum


func present_site(slot: int, site: String) -> void:
    var previous: Device = _devices.get(slot)
    if previous and previous.site == site: return
    if not MODELS.has(site):
        if previous: _remove(slot, true)
        return

    if previous: _remove(slot, false)
    var model: Dictionary = MODELS[site]
    var script: GDScript = model.prop
    var device := Device.new()
    device.site = site
    device.prop = script.new()
    device.prop.name = "%s%d" % [model.name, slot]
    device.aperture = model.aperture
    device.grips = model.grips.duplicate()
    if site == "gmail": device.grips.append(MAT_GRIP)
    add_child(device.prop)
    var poses: Dictionary = _poses.get_or_add(slot, {})
    if poses.has(site): device.prop.transform = poses[site]
    else: device.prop.transform = _spawn_pose(device.grips, model.get("scale", 1.))
    _clamp_device(device)
    device.screen = device.prop.get_node("Screen") as Marker3D
    device.feed = Feed.new()
    device.feed.setup(device.aperture)
    device.screen.add_child(device.feed)
    _devices[slot] = device

    _scene.desktop.set_device(slot, true)
    var window = _scene.desktop.frame("app%d" % slot)
    if window:
        if previous: _scene.desktop.show_in_world(window.id)
        if window.workspace == _scene.desktop.workspace and not window.minimized: _select(slot)
    set_process(true)


func _spawn_pose(grips: Array, scale: float, stage := false) -> Transform3D:
    var camera: Camera3D = _scene.camera
    var area: Rect2 = _scene.desktop.room()
    var fraction := Vector2(.68, .65)
    if stage: fraction = Vector2(.28, .82)
    var point := area.position + area.size * fraction
    var ground: Variant = _scene.navigation.ground_at(point)
    var right := camera.global_basis.x.slide(Vector3.UP).normalized()
    if not right.is_finite() or right.is_zero_approx(): right = Vector3.RIGHT
    var focus: Vector3 = _scene.navigation.focus_point
    var position: Vector3 = ground if ground is Vector3 else focus + right * 3.2
    var face := camera.global_basis.z.slide(Vector3.UP)
    if not face.is_finite() or face.is_zero_approx(): face = right.cross(Vector3.UP)
    var bearing := atan2(face.x, face.z) - .16
    # Separate each newly placed object in the current view. A browser and
    # the band remain independently movable even when one is minimized.
    for device: Device in _devices.values():
        var distance := 3.9 if stage or device.site == "hologram" else 4.7
        if device.prop.position.distance_to(position) < distance:
            var side := -1. if (device.prop.position - focus).dot(right) > 0. else 1.
            position = device.prop.position + right * distance * side
    var pose := Transform3D(Basis(Vector3.UP, bearing).scaled(Vector3.ONE * scale), position)
    if _devices.size() <= 1 and ground is Vector3:
        # Leave room around the prop and for its contextual controls. Fit
        # the actual projection so compact windows do not crop the badge.
        point = camera.unproject_position(position)
        var bounds := Rect2(point, Vector2.ZERO)
        for grip: AABB in grips:
            for corner in 8:
                var at := pose * grip.get_endpoint(corner)
                if camera.is_position_behind(at): return pose
                bounds = bounds.expand(camera.unproject_position(at))
        area = area.grow(-U.px(U.SM))
        if not stage: area.size.y -= U.px(U.COMPACT)
        var edge := area.end - bounds.size
        var fitted := Vector2(clampf(bounds.position.x, area.position.x, maxf(area.position.x, edge.x)),
            clampf(bounds.position.y, area.position.y, maxf(area.position.y, edge.y)))
        var adjusted: Variant = _scene.navigation.ground_at(point + fitted - bounds.position)
        if adjusted is Vector3: pose.origin = adjusted
    return pose


func _clamp_device(device: Device) -> void:
    var prop := device.prop
    var bounds := Vector2(2., 2.) * STAGE_SCALE
    if device.site != "hologram":
        bounds = Vector2.ZERO
        var orientation := Transform3D(prop.basis, Vector3.ZERO)
        for grip: AABB in device.grips:
            var extent := orientation * grip
            var edge := extent.position.abs().max(extent.end.abs())
            bounds = bounds.max(Vector2(edge.x, edge.z))
    prop.position = Navigation.clamp_ground(prop.position, bounds + Vector2.ONE * .06)


func _window_released(slot: int) -> void:
    if _devices.has(slot): _remove(slot, false)
    _query_at.erase(slot)
    _poses.erase(slot)
    _seen_at.erase(slot)


func _remove(slot: int, restore_window: bool) -> void:
    if _drag == slot:
        if _placing: cancel_edit()
        else: _finish_drag()
    if _selected == slot: _select(-1)
    var device := _devices[slot]
    var poses: Dictionary = _poses.get_or_add(slot, {})
    poses[device.site] = device.prop.transform
    remove_child(device.prop)
    device.prop.queue_free()
    _devices.erase(slot)
    if restore_window: _scene.desktop.set_device(slot, false)
    _sync_processing()


func _process(_delta: float) -> void:
    var desk = _scene.desktop
    var footprints := PackedVector4Array()
    for slot: int in _devices:
        var device := _devices[slot]
        var prop := device.prop
        if slot != STAGE: _present_feed(slot, device)
        if not prop.visible:
            if _selected == slot:
                cancel_edit()
                _select(-1)
            continue
        if footprints.size() < FOOTPRINT_LIMIT:
            var right := prop.basis.x
            footprints.append(Vector4(prop.position.x, prop.position.z, right.x, right.z))
    _update_footprints(footprints)
    _present_tools()


func _present_tools() -> void:
    _tools.visible = _devices.has(_selected) and not _scene.panel and not _scene.builder.selected_id
    if _tools.visible:
        var room: Rect2 = _scene.desktop.room()
        var extent := _tools.get_combined_minimum_size()
        _tools.size = extent
        _tools.position = Vector2(room.get_center().x - extent.x * .5, room.end.y - extent.y).round()


func _sync_processing() -> void:
    var updates := _devices.size() > 1 or _selected == STAGE
    set_process(updates)
    if not updates: _process(0.)


func _present_feed(slot: int, device: Device) -> void:
    var desk = _scene.desktop
    var window = desk.frame("app%d" % slot)
    device.prop.visible = window != null and not window.minimized and window.workspace == desk.workspace
    if not device.prop.visible: return
    if window.is_expanding(): device.feed.hide()
    else: device.feed.present(desk.host.feeds.info(slot), desk.host.feeds.texture(slot))


func _frame_exposed(slot: int) -> void:
    var device: Device = _devices.get(slot)
    if device: _present_feed(slot, device)


func _update_footprints(footprints: PackedVector4Array) -> void:
    if footprints == _footprints: return
    _footprints = footprints
    _scene.set_device_footprints(footprints)


func _select(slot: int) -> void:
    if _selected == slot: return
    if _devices.has(_selected): _devices[_selected].prop.call("set_selected", false)
    _selected = slot
    _browser.visible = slot != STAGE
    if _devices.has(slot): _devices[slot].prop.call("set_selected", true)
    else: _tools.hide()
    _sync_processing()


func _turn_once() -> void:
    if not _devices.has(_selected): return
    var device := _devices[_selected]
    var prop := device.prop
    prop.rotation.y = wrapf(prop.rotation.y + PI / 6., -PI, PI)
    _clamp_device(device)
    if _selected == STAGE and not _placing: stage_moved.emit(prop.transform)


func _open_browser() -> void:
    if _selected < 0: return
    cancel_edit()
    _scene.desktop.open_from_device(_selected, _screen_bounds(_devices[_selected]))
    _select(-1)


func has_visible_feed() -> bool:
    if not _scene: return false
    var desk = _scene.desktop
    if not desk.host.feeds: return false
    for slot: int in _devices:
        if slot == STAGE: continue
        var window = desk.frame("app%d" % slot)
        if window and not window.minimized and window.workspace == desk.workspace \
                and desk.host.feeds.texture(slot) and not _screen_off_camera(slot):
            return true
    return false


func _screen_off_camera(slot: int) -> bool:
    var device: Device = _devices.get(slot)
    var camera: Camera3D = _scene.camera
    if not device or not camera.current: return false
    var viewport := camera.get_viewport().get_visible_rect()
    if not viewport.has_area(): return false
    # A new buffer can change how it fits the screen. Cover only when the
    # whole aperture is outside the viewport, allowing for subpixel edges.
    var bounds := _projected_bounds(device.screen, device.aperture)
    return bounds.has_area() and not viewport.grow(1.).intersects(bounds)


func _screen_bounds(device: Device) -> Rect2:
    var size := (device.feed.mesh as QuadMesh).size if device.feed.visible else device.aperture
    return _projected_bounds(device.screen, size).intersection(_scene.desktop.room())


func _projected_bounds(screen: Marker3D, dimensions: Vector2) -> Rect2:
    var camera: Camera3D = _scene.camera
    var pose := camera.get_camera_transform()
    var center := camera.unproject_position(screen.global_position)
    if not center.is_finite(): return Rect2()
    var half := dimensions * .5
    var area := Rect2(center, Vector2.ZERO)
    for corner: Vector2 in [Vector2(-half.x, -half.y), Vector2(-half.x, half.y), half, Vector2(half.x, -half.y)]:
        var at := screen.to_global(Vector3(corner.x, corner.y, 0.))
        # When the aperture crosses the near plane, let the renderer clip it.
        if (pose.origin - at).dot(pose.basis.z) <= camera.near: return Rect2()
        var point := camera.unproject_position(at)
        if not point.is_finite(): return Rect2()
        area = area.expand(point)
    return area


func _place() -> void:
    if _placing:
        _finish_drag()
        return
    if not _devices.has(_selected): return
    _scene.desktop.release_focus()
    _drag = _selected
    _initial = _devices[_drag].prop.transform
    _placing = true
    _sync_labels()


func cancel_edit() -> void:
    if _devices.has(_drag): _devices[_drag].prop.transform = _initial
    _finish_drag()


func _finish_drag() -> void:
    if _drag == STAGE and _devices[STAGE].prop.transform != _initial:
        stage_moved.emit(_devices[STAGE].prop.transform)
    _drag = -1
    _rotate_drag = false
    _drag_moved = false
    if not _placing: return
    _placing = false
    _sync_labels()


func _start_drag(slot: int, event: InputEventMouseButton) -> void:
    _scene.desktop.release_focus()
    _drag = slot
    var prop := _devices[slot].prop
    _initial = prop.transform
    var ground: Variant = _scene.navigation.ground_at(event.position)
    _drag_offset = prop.position - ground if ground is Vector3 else null
    _drag_press = event.position
    _rotate_drag = event.shift_pressed


func _drag_motion(point: Vector2) -> void:
    var device := _devices[_drag]
    var prop := device.prop
    if _rotate_drag:
        var bearing := _initial.basis.orthonormalized().get_euler().y
        var camera: Camera3D = _scene.camera
        var travel := (point.x - _drag_press.x) / camera.get_viewport().get_visible_rect().size.y
        prop.rotation.y = wrapf(bearing + travel * TAU, -PI, PI)
    else:
        var ground: Variant = _scene.navigation.ground_at(point, false)
        if not ground is Vector3: return
        if _drag_offset == null: _drag_offset = prop.position - ground
        prop.position = ground + _drag_offset
    _clamp_device(device)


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
        var reach: float = _scene.navigation.view_height / 18.
        var device := _devices[_drag]
        device.prop.position += axes[key] * reach
        _clamp_device(device)
    return true


func captured(event: InputEvent) -> bool:
    if _drag == -1: return false
    if event is InputEventKey: return _placement_key(event)
    if _placing: return false
    var released: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
    if event is InputEventMouseMotion or released:
        _drag_moved = _drag_moved or _drag_press.distance_to(event.position) >= DRAG_THRESHOLD
        if _drag_moved: _drag_motion(event.position)
    if released:
        var clicked := not _drag_moved and not _rotate_drag
        _finish_drag()
        if clicked: _open_browser()
    return event is InputEventMouse or event is InputEventGesture


func press(event: InputEventMouseButton) -> bool:
    if _placing:
        var ground: Variant = _scene.navigation.ground_at(event.position)
        if ground is Vector3:
            var device := _devices[_drag]
            device.prop.position = ground
            _clamp_device(device)
            _finish_drag()
        return true
    var slot := _hit(event.position)
    _select(slot)
    if slot == -1: return false
    _start_drag(slot, event)
    return true


func _hit(point: Vector2) -> int:
    if _devices.is_empty(): return -1
    var camera: Camera3D = _scene.camera
    var origin := camera.project_ray_origin(point)
    var ray := camera.project_ray_normal(point)
    var nearest := INF
    var target := -1
    for slot: int in _devices:
        var device := _devices[slot]
        if not device.prop.visible: continue
        var distance := _grip_distance(device, origin, ray)
        if distance < nearest:
            nearest = distance
            target = slot
    return target


func _grip_distance(device: Device, origin: Vector3, ray: Vector3) -> float:
    var local := device.prop.global_transform.affine_inverse()
    var at := local * origin
    var direction := local.basis * ray
    var distance := INF
    for grip: AABB in device.grips:
        var hit: Variant = grip.intersects_ray(at, direction)
        if hit != null: distance = minf(distance, origin.distance_to(device.prop.to_global(hit)))
    return distance
