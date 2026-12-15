extends RefCounted
## Remember where the Windows drop occurred, independently of how long it
## takes to copy the file. No UI references survive the transfer.
const Tabletop = preload("res://core/tabletop.gd")


static func aim(stage, pointer: Vector2, target: String) -> Dictionary:
    var db = stage.db
    var result := {"area":db.area, "yaw":stage.yaw}
    if target and db.spec(target).get("surface",false):
        var lens: Camera3D = stage.camera
        result.on = target
        result.transform = db.world_transform(db.objects[target])
        result.eye = lens.project_ray_origin(pointer)
        result.ray = lens.project_ray_normal(pointer)
    else:
        if target and db.objects.get(target,{}).get("kind","") not in ["rug","crest_rug","stepping_stones"]:
            return {}
        var hit = stage.point(pointer)
        if hit == null:return {}
        result.floor = Vector2(snappedf(hit.x,.05),snappedf(hit.z,.05))
    return result


# A changing destination, a different room or a failed collision test
# leaves a normal pocket import. The disk original is never moved.
static func candidate(db, drop: Dictionary, pocket: Dictionary) -> Dictionary:
    if db.area != drop.area:return {}
    var desc: Dictionary = db.catalog[pocket.kind]
    if not desc.get("file",false) or not desc.get("small",false):return {}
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
    var why := Tabletop.locate_ray(drop.eye,drop.ray,desc,pose,spec.size,base.yaw,
        drop.yaw,item,spec.get("shelves",{}))
    return {} if why else item

