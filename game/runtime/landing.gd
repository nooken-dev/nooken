extends RefCounted
## Remember where the file drop occurred, independently of how long it
## takes to copy the file. No UI references survive the transfer.
const Tabletop = preload("res://runtime/tabletop.gd")


static func aim(stage, pointer: Vector2, target: String) -> Dictionary:
    var db = stage.db
    var result := {"area":db.area, "yaw":stage.yaw}
    if target and db.spec(target).get("surface",false):
        var lens: Camera3D = stage.camera
        result.on = target
        result.transform = db.world_transform(db.objects[target])
        result.eye = lens.project_ray_origin(pointer)
        result.ray = lens.project_ray_normal(pointer)
        if stage.surface:
            var frame:Transform3D=(stage.table.transform*stage.surface.frame(result.transform.origin)).affine_inverse()
            result.eye=frame*result.eye
            result.ray=frame.basis*result.ray
    else:
        if target and not db.spec(target).get("under",false):
            return {}
        var hit = stage.point(pointer)
        if hit == null:return {}
        result.floor = Vector2(snappedf(hit.x,.05),snappedf(hit.z,.05))
    return result


# Keep the first file under the pointer. Pack the rest alongside it in
# camera-facing rows. Native placement checks the entire set atomically.
static func group(db, drop: Dictionary, copies: Array, turn: int) -> Array:
    var positions := []
    var spacing := Vector2.ZERO
    for copy: Dictionary in copies:
        var placed := candidate(db,drop,copy)
        if placed.is_empty():return []
        var size: Array = db.catalog[copy.kind].size
        spacing = spacing.max(Vector2(size[0],size[1]))
        positions.append(placed)
    if positions.size() < 2:return positions
    var origin: Dictionary = positions[0]
    var columns := ceili(sqrt(positions.size()))
    var gap := spacing + Vector2(.035,.035)
    for i in range(1,positions.size()):
        var cell := Vector2(i % columns,floori(float(i)/columns)).rotated(turn * PI * .5)
        var offset := (cell * gap).rotated(-origin.yaw)
        positions[i].x = origin.x + offset.x
        positions[i].z = origin.z + offset.y
    return positions


# A changing destination, a different room or a failed collision test
# leaves a normal pocket import. The disk original is never moved.
static func candidate(db, drop: Dictionary, pocket: Dictionary) -> Dictionary:
    if db.area != drop.area:return {}
    var desc: Dictionary = db.catalog[pocket.kind]
    if not desc.get("small",false) or (pocket.kind!="link" and not desc.get("file",false)):return {}
    var item := pocket.duplicate(true)
    item.merge({"holder":"","area":drop.area,"slot":0,"yaw":drop.yaw},true)
    if drop.has("floor"):
        item.x = drop.floor.x
        item.z = drop.floor.y
        return item
    var id: String = drop.on
    var base: Dictionary = db.objects.get(id,{})
    if not base or base.holder or base.area!=drop.area:return {}
    var pose: Transform3D = db.world_transform(base)
    if not pose.is_equal_approx(drop.transform):return {}
    var spec: Dictionary = db.spec(id)
    if not spec.get("surface",false):return {}
    item.on = id
    var why := Tabletop.locate_ray(drop.eye,drop.ray,desc,pose,db.tabletop_size(id),base.yaw,
        drop.yaw,item,spec.get("shelves",{}))
    return {} if why else item

