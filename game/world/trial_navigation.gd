extends RefCounted
## Movement in the bundled trial snapshot. The island still supplies the
## shoreline, terrain height, camera, animation and keyboard controls.

const REACH := 1.2
const ROOM_SIZES := [Vector2(4,4), Vector2(6,5), Vector2(8,6)]

var _obstacles: Dictionary = {}
var _footprints: Dictionary = {}
var _limits: Dictionary = {}
var _route: Variant


func setup(island: Dictionary, catalog: Dictionary) -> void:
    _limits["bay"] = Vector2(44,44)
    for id: String in island.get("islands", {}):
        _limits[id] = _limits["bay"]
    for item: Dictionary in island.objects.values():
        var spec: Dictionary = catalog.get(item.kind, {})
        if spec.is_empty() or item.holder or item.on or spec.get("roof",false): continue
        var size: Array = spec.get("collision",spec.size)
        var half := Vector2(float(size[0]),float(size[1])) * .5
        var angle := -float(item.yaw)
        var center := Vector2(float(item.x),float(item.z))
        if spec.get("wall",false) and item.kind not in ["wall_frame","wall_cinema"]:
            center += Vector2(0.,half.y-.076).rotated(angle)
        var footprint := {"center":center,"angle":angle,"half":half}
        _footprints[item.id] = footprint
        if spec.get("room",false):
            _limits[item.id] = ROOM_SIZES[clampi(int(item.get("size",1)),0,2)]
        if spec.get("walk",false): continue
        if not _obstacles.has(item.area): _obstacles[item.area] = []
        var area: Array = _obstacles[item.area]
        if item.kind in ["arch","rose_arch"] or (item.get("open",false) and item.kind in ["door","gate"]):
            for side in [-1.,1.]:
                area.append({"center":center+Vector2(side*.849,0.).rotated(angle),
                    "angle":angle,"half":Vector2(.151,half.y)})
        else:
            area.append(footprint)


func can_stand(area: String, point: Vector2, radius: float) -> bool:
    if not point.is_finite(): return false
    var limits: Vector2 = _limits.get(area, Vector2(6,5))
    if absf(point.x) > limits.x-radius or absf(point.y) > limits.y-radius: return false
    var blocked: Array = _obstacles.get(area, [])
    for footprint: Dictionary in blocked:
        if _edge_distance(point,footprint) < radius: return false
    return true


func walk(area: String, from: Vector2, delta: Vector2, radius: float) -> Vector2:
    if can_stand(area,from+delta,radius): return from+delta
    var side := from+Vector2(delta.x,0.)
    if can_stand(area,side,radius): from = side
    var forward := from+Vector2(0.,delta.y)
    return forward if can_stand(area,forward,radius) else from


func in_reach(from: Vector2, id: String, point: Vector2) -> bool:
    if _footprints.has(id): return _edge_distance(from,_footprints[id]) < REACH
    return from.distance_to(point) < REACH


func request_path(area: String, from: Vector2, to: Vector2, radius: float, coast: PackedVector2Array) -> void:
    _route = PackedVector2Array()
    var segments := maxi(1,ceili(from.distance_to(to)/radius))
    for step in range(1,segments+1):
        var point := from.lerp(to,float(step)/segments)
        if not can_stand(area,point,radius) or (not coast.is_empty() and not Geometry2D.is_point_in_polygon(point,coast)):
            return
    _route.append(to)


func request_approach(area: String, from: Vector2, id: String, point: Vector2, radius: float, coast: PackedVector2Array) -> void:
    var footprint: Dictionary = _footprints.get(id,{"center":point,"angle":0.,"half":Vector2.ZERO})
    var angle: float = footprint.angle
    var half: Vector2 = footprint.half
    var center: Vector2 = footprint.center
    var candidates: Array[Vector2] = []
    for side in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
        candidates.append(center+(side*(half+Vector2.ONE*(radius+.12))).rotated(angle))
    candidates.sort_custom(func(a: Vector2, b: Vector2): return from.distance_squared_to(a)<from.distance_squared_to(b))
    for target: Vector2 in candidates:
        request_path(area,from,target,radius,coast)
        if not _route.is_empty(): return


func poll_path() -> Variant:
    var route: Variant = _route
    _route = null
    return route


func cancel_path() -> void:
    _route = null


func _edge_distance(point: Vector2, footprint: Dictionary) -> float:
    var local: Vector2 = (point-footprint.center).rotated(-footprint.angle)
    return (local.abs()-footprint.half).max(Vector2.ZERO).length()
