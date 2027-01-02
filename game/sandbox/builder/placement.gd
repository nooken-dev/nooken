extends RefCounted
## Edits small, grounded objects in the sandbox and saves committed poses per profile.

signal changed
signal save_failed

const Config := preload("res://config/game_config.gd")
const Library := preload("res://sandbox/builder/library.gd")
const Navigation := preload("res://sandbox/navigation.gd")
const FootprintShader := preload("res://assets/shaders/plan.gdshader")
const DRAG_THRESHOLD := 8.
const TURN := PI * .5
const MAX_ID := 0x7fffffff


class Piece:
    var uid: int
    var kind: String
    var prop: Node3D
    var bounds: AABB


var active := false
var placing: bool:
    get: return _preview != null
var selected_id: String:
    get:
        if _preview: return _preview_id
        return _selected.kind if _selected else ""
var dragging := false

var _camera: Camera3D
var _navigation: Navigation
var _objects: Node3D
var _path := ""
var _pieces: Dictionary[int, Piece] = {}
var _next_id := 1
var _preview: Node3D
var _preview_id := ""
var _selected: Piece
var _footprint: MeshInstance3D
var _footprint_mesh: PlaneMesh
var _footprint_paint: ShaderMaterial
var _held := false
var _press_point := Vector2.ZERO
var _start_pose := Transform3D.IDENTITY
var _drag_offset: Variant


func setup(scene, profile_path: String) -> void:
    _camera = scene.camera
    _navigation = scene.navigation
    _path = profile_path
    _objects = Node3D.new()
    _objects.name = "BuilderObjects"
    scene.add_child(_objects)
    _footprint_mesh = PlaneMesh.new()
    _footprint_paint = ShaderMaterial.new()
    _footprint_paint.shader = FootprintShader
    _footprint_paint.set_shader_parameter("stamp", true)
    _footprint_paint.set_shader_parameter("ink", Color(.22, .63, .89))
    _footprint = MeshInstance3D.new()
    _footprint.name = "BuilderFootprint"
    _footprint.mesh = _footprint_mesh
    _footprint.material_override = _footprint_paint
    _footprint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _footprint.hide()
    scene.add_child(_footprint)
    _load()


func set_active(value: bool) -> void:
    if active == value: return
    active = value
    if not active:
        _end_drag(false)
        _discard_preview()
        _selected = null
    _sync_footprint()
    changed.emit()


func pick(id: String) -> void:
    if not active or not Library.ENTRIES.has(id): return
    _end_drag(false)
    _discard_preview()
    _selected = null
    _preview_id = id
    _preview = Library.make(id)
    _preview.name = "BuilderPreview"
    _preview.hide()
    for mesh: GeometryInstance3D in _preview.find_children("*", "GeometryInstance3D", true, false):
        mesh.transparency = .35
        mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _objects.add_child(_preview)
    _sync_footprint()
    changed.emit()


func rotate(fine := false) -> void:
    if not active or not selected_id: return
    var prop := _preview if _preview else _selected.prop
    var before := prop.global_transform
    var step := deg_to_rad(Config.number("builder.grid", "fine_rotation_degrees", 15., 1., 90.)) if fine else TURN
    var yaw := wrapf(prop.global_rotation.y + step, -PI, PI)
    _pose(prop, selected_id, prop.global_position, yaw)
    # A rotation during a drag belongs to that same operation.
    if not placing and not _held and not _save(): prop.global_transform = before
    _sync_footprint()
    changed.emit()


func remove_selected() -> void:
    if not active or not _selected: return
    _end_drag(false)
    var piece := _selected
    _pieces.erase(piece.uid)
    if _save():
        _selected = null
        piece.prop.hide()
        piece.prop.queue_free()
    else:
        _pieces[piece.uid] = piece
    _sync_footprint()
    changed.emit()


func cancel_operation() -> bool:
    if placing: _discard_preview()
    elif _held: _end_drag(false)
    elif _selected: _selected = null
    else: return false
    _sync_footprint()
    changed.emit()
    return true


func captured(event: InputEvent, over_field := true) -> bool:
    if not active: return false
    if event is InputEventKey: return _shortcut(event)
    if not _held: return false
    if event is InputEventMouseMotion:
        if over_field: _drag_to(event.position, event.shift_pressed)
        return true
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
            if not over_field or event.is_canceled():
                cancel_operation()
            else:
                _drag_to(event.position, event.shift_pressed)
                var was_dragging := dragging
                _end_drag(true)
                _sync_footprint()
                if was_dragging: changed.emit()
        return true
    return event is InputEventGesture or event is InputEventScreenDrag or event is InputEventScreenTouch


func press(event: InputEventMouseButton) -> bool:
    if not active or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT: return false
    if placing:
        track(event.position, event.shift_pressed)
        if _preview.visible: _place()
        return true
    _selected = _hit(event.position)
    if _selected:
        _held = true
        _press_point = event.position
        _start_pose = _selected.prop.global_transform
        var ground: Variant = _navigation.ground_at(event.position, false)
        _drag_offset = _start_pose.origin - ground if ground is Vector3 else null
    _sync_footprint()
    changed.emit()
    return true


func track(point: Vector2, fine := false) -> void:
    if not placing: return
    # The scene supplies an invalid pointer while the cursor is over a control.
    var ground: Variant = _navigation.ground_at(point, false)
    _preview.visible = ground is Vector3
    if _preview.visible:
        _pose(_preview, _preview_id, _snap(ground, fine), _preview.global_rotation.y)
    _sync_footprint()


func _shortcut(event: InputEventKey) -> bool:
    if not event.pressed or event.ctrl_pressed or event.meta_pressed or event.alt_pressed: return false
    var key := event.keycode if event.keycode else event.physical_keycode
    match key:
        KEY_ESCAPE:
            return event.echo or cancel_operation()
        KEY_R:
            if not event.echo: rotate(event.shift_pressed)
            return true
        KEY_DELETE:
            if not _selected: return false
            if not event.echo: remove_selected()
            return true
    return false


func _place() -> void:
    var piece := _add_piece(_next_id, _preview_id, _preview.global_position, _preview.global_rotation.y)
    if not _save():
        _pieces.erase(piece.uid)
        piece.prop.hide()
        piece.prop.queue_free()
        return
    _advance_id()
    _discard_preview()
    _selected = piece
    _sync_footprint()
    changed.emit()


func _discard_preview() -> void:
    if not _preview: return
    _preview.hide()
    _preview.queue_free()
    _preview = null
    _preview_id = ""


func _drag_to(point: Vector2, fine: bool) -> void:
    if not dragging and _press_point.distance_squared_to(point) < DRAG_THRESHOLD * DRAG_THRESHOLD: return
    var ground: Variant = _navigation.ground_at(point, false)
    if not ground is Vector3: return
    if _drag_offset == null: _drag_offset = _start_pose.origin - ground
    var prop := _selected.prop
    _pose(prop, _selected.kind, _snap(ground + _drag_offset, fine), prop.global_rotation.y)
    _sync_footprint()
    if not dragging:
        dragging = true
        changed.emit()


func _end_drag(commit: bool) -> void:
    if not _held: return
    _held = false
    dragging = false
    var prop := _selected.prop
    if prop.global_transform != _start_pose and (not commit or not _save()):
        prop.global_transform = _start_pose


func _snap(point: Vector3, fine: bool) -> Vector3:
    var spacing := Config.number("builder.grid", "shift_spacing", .01, .005, 2.) if fine \
        else Config.number("builder.grid", "normal_spacing", .25, .01, 2.)
    return Vector3(snappedf(point.x, spacing), 0., snappedf(point.z, spacing))


func _pose(prop: Node3D, kind: String, point: Vector3, yaw: float) -> void:
    var half: Vector2 = Library.ENTRIES[kind].footprint * .5
    # Project the rotated footprint onto the world axes before bounding its center.
    var across := absf(cos(yaw))
    var along := absf(sin(yaw))
    var margin := Vector2(half.x * across + half.y * along, half.x * along + half.y * across)
    prop.global_transform = Transform3D(Basis(Vector3.UP, yaw), Navigation.clamp_ground(point, margin))


func _sync_footprint() -> void:
    var prop := _preview
    if not prop and _selected: prop = _selected.prop
    _footprint.visible = active and prop != null and prop.visible
    if not _footprint.visible: return
    var size: Vector2 = Library.ENTRIES[selected_id].footprint
    if _footprint_mesh.size != size:
        _footprint_mesh.size = size
        _footprint_paint.set_shader_parameter("full_size", size)
    var pose := prop.global_transform
    pose.origin.y += .025
    _footprint.global_transform = pose


func _hit(point: Vector2) -> Piece:
    if not point.is_finite(): return null
    var start := _camera.project_position(point, _camera.near)
    var end := _camera.project_position(point, _camera.far)
    var nearest := INF
    var target: Piece
    for piece: Piece in _pieces.values():
        var pose := piece.prop.global_transform
        var inverse := pose.affine_inverse()
        var hit: Variant = piece.bounds.intersects_segment(inverse * start, inverse * end)
        if not hit is Vector3: continue
        var distance := start.distance_squared_to(pose * hit)
        if distance <= nearest:
            nearest = distance
            target = piece
    return target


func _add_piece(uid: int, kind: String, point: Vector3, yaw: float) -> Piece:
    var piece := Piece.new()
    piece.uid = uid
    piece.kind = kind
    piece.prop = Library.make(kind)
    piece.prop.name = "Piece%d" % uid
    _objects.add_child(piece.prop)
    _pose(piece.prop, kind, point, yaw)
    var inverse := piece.prop.global_transform.affine_inverse()
    for mesh: MeshInstance3D in piece.prop.find_children("*", "MeshInstance3D", true, false):
        piece.bounds = piece.bounds.merge((inverse * mesh.global_transform) * mesh.get_aabb())
    _pieces[uid] = piece
    return piece


func _advance_id() -> void:
    while _pieces.has(_next_id):
        _next_id = posmod(_next_id, MAX_ID) + 1


func _load() -> void:
    var file := ConfigFile.new()
    if file.load(_path) != OK: return
    var records: Variant = file.get_value("builder", "objects", [])
    if not records is Array: return
    for entry: Variant in records:
        if not entry is Dictionary: continue
        var uid: Variant = entry.get("uid")
        var kind: Variant = entry.get("kind")
        var position: Variant = entry.get("position")
        var yaw: Variant = entry.get("yaw")
        if not uid is int or uid < 1 or uid > MAX_ID or _pieces.has(uid): continue
        if not kind is String or not Library.ENTRIES.has(kind): continue
        if not position is Vector3 or not position.is_finite(): continue
        if not (yaw is float or yaw is int) or not is_finite(yaw): continue
        _add_piece(uid, kind, position, wrapf(yaw, -PI, PI))
        _next_id = maxi(_next_id, uid)
    _advance_id()


func _save() -> bool:
    var file := ConfigFile.new()
    var records: Array[Dictionary] = []
    for piece: Piece in _pieces.values():
        records.append({"uid": piece.uid, "kind": piece.kind,
            "position": piece.prop.global_position, "yaw": piece.prop.global_rotation.y})
    file.set_value("builder", "objects", records)
    var result := DirAccess.make_dir_recursive_absolute(_path.get_base_dir())
    var pending := "%s.%d.tmp" % [_path, OS.get_process_id()]
    if result == OK: result = file.save(pending)
    if result == OK: result = DirAccess.rename_absolute(pending, _path)
    if result != OK:
        if FileAccess.file_exists(pending): DirAccess.remove_absolute(pending)
        save_failed.emit()
    return result == OK
