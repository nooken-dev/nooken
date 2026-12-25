extends RefCounted
## Align the back of a single floor piece to the face nearest the pointer.

const CLEARANCE := .025

class Face:
    var center: Vector2
    var yaw: float
    var half_width: float
    var depth: float
    var inside: bool

    func _init(at: Vector2, angle: float, width: float, face_depth: float, interior: bool) -> void:
        center = at
        yaw = angle
        half_width = width
        depth = face_depth
        inside = interior

var _faces: Array[Face] = []
var _room_half := Vector2.ZERO
var _room_inset := 0.
var _dirty := true

static func eligible(spec: Dictionary) -> bool:
    for flag in ["small", "wall", "segment", "roof", "room", "yard", "walk", "under", "file"]:
        if spec.get(flag, false): return false
    return true

func invalidate() -> void:
    _dirty = true

func pose(stage, point: Vector2, size: Array, spacing: float, reach: float) -> Dictionary:
    if reach <= 0.: return {}
    if _dirty: _collect(stage)
    var closest := INF
    var result := {}
    for face in _faces:
        var local := (point - face.center).rotated(face.yaw)
        if absf(local.x) > face.half_width: continue
        var side := -1. if not face.inside and local.y < 0. else 1.
        var gap := local.y * side - face.depth
        var flush := face.depth + float(size[1]) * .5 + CLEARANCE
        if gap < -reach or local.y * side > flush + reach: continue
        var distance := absf(gap)
        if distance >= closest: continue

        # Use one grid along a run of panels, including across their seams.
        var tangent := Vector2.RIGHT.rotated(-face.yaw)
        var through := snappedf(point.dot(tangent), spacing)
        if face.inside:
            var limit := _room_half.dot(tangent.abs()) - _room_inset - float(size[0]) * .5 - CLEARANCE
            if limit < 0.: continue
            through = clampf(through, -limit, limit)
        var offset := Vector2(through - face.center.dot(tangent), flush * side)
        var at := face.center + offset.rotated(-face.yaw)
        closest = distance
        result = {"x": at.x, "z": at.y, "yaw": wrapf(face.yaw + (PI if side < 0. else 0.), -PI, PI)}
    return result

func _collect(stage) -> void:
    _dirty = false
    _faces.clear()
    _room_inset = 0.
    _room_half = stage.db.dimensions(stage.db.area)
    # Built partitions have two usable faces. The shell only has a floor
    # on its inward side, even when the camera has cut away the wall.
    for id: String in stage.boxes:
        var box: Dictionary = stage.boxes[id]
        if box.packed: continue
        var kind: String = box.kind
        var spec: Dictionary = stage.db.catalog[kind]
        if kind not in ["wall", "window"] and spec.get("stroke", "") != "wall": continue
        var item: Dictionary = stage.db.objects[id]
        if not is_zero_approx(item.y): continue
        _faces.append(Face.new(Vector2(item.x, item.z), item.yaw, spec.size[0] * .5, spec.size[1] * .5, false))

    for part: Node3D in stage.room_shell.get_children():
        if not part.has_meta("normal") or part.get_meta("section", "wall") not in ["wall", "window"]: continue
        var bounds := _shell_bounds(part)
        if not bounds.has_volume(): continue
        var inward: Vector2 = part.get_meta("normal")
        var center := Vector2(part.position.x, part.position.z)
        var depth := bounds.end.z
        _room_inset = maxf(_room_inset, _room_half.dot(inward.abs()) + center.dot(inward) + depth)
        _faces.append(Face.new(center, part.rotation.y, bounds.size.x * .5, depth, true))

func _shell_bounds(part: Node3D) -> AABB:
    # Use the actual trim depth. Cottage, office and lunar walls have
    # different baseboards and fittings.
    var frame := part.global_transform.orthonormalized().affine_inverse()
    var bounds: AABB = frame * part.global_transform * part.get_aabb() if part is MeshInstance3D else AABB()
    for mesh: MeshInstance3D in part.find_children("*", "MeshInstance3D", true, false):
        var child := frame * mesh.global_transform * mesh.get_aabb()
        bounds = bounds.merge(child) if bounds.has_volume() else child
    return bounds
