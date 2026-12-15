extends RefCounted
## The same transformed bounds Stage uses for picking. Occupancy changes only
## after a committed placement, so visiting an island full of props stays cheap.

const MEADOWS := [Vector2(-2.4, 4.3), Vector2(-11.2, 1.9), Vector2(4., -4.8),
    Vector2(4., 9.3), Vector2(-7.2, -8.6), Vector2(14., 3.)]
const FLIGHT_RADIUS := .52
const REACH := 5.6
const LIFT := 10.4
const TRACKS := [[4.67, 4.80, 4.93], [1.74, 1.862, 1.995], [6.078, 6.233, 6.394]]
const CELL := 3.

var land
var stage
var waypoints: Array[PackedVector2Array] = []
var blooms: Array[Vector3] = []
var _buckets := {}


func setup(world: Node3D) -> void:
    stage = world
    land = stage.bay
    _beaches()


# The shore is permanently outside the build area. Sample the same ground
# function as the player and stay away from the jetty and beach details.
func _beaches() -> void:
    var stones := PackedVector2Array()
    for decor in land._seascape.get_children():
        if decor is MultiMeshInstance3D and (decor.name.begins_with("Shingle") or decor.name.begins_with("Starfish")):
            for index in decor.multimesh.instance_count:
                var pos: Vector3 = decor.multimesh.get_instance_transform(index).origin
                stones.append(Vector2(pos.x,pos.z))
    for angles: Array in TRACKS:
        var stops := PackedVector2Array()
        for angle: float in angles:
            var edge: Vector2 = land._coast(angle)
            var outward := edge.normalized()
            var sand: float = land._beach_width(angle)
            var along := outward.orthogonal()
            var best := 0.
            var spot := Vector2.ZERO
            for depth in [.54,.664,.47]:
                for slip in [.0,.43,-.4,.742,-.739]:
                    var pos: Vector2 = edge + outward*sand*depth + along*slip
                    var dist := 1.
                    for stone: Vector2 in stones:
                        dist = minf(dist,stone.distance_squared_to(pos))
                    if dist > best and land.can_walk(pos):
                        best = dist
                        spot = pos
            if best > .0:
                stops.append(spot)
                var step := spot+along*.539
                var usable: bool = land.can_walk(step)
                for stone: Vector2 in stones:
                    if stone.distance_squared_to(step)<.082:
                        usable = false
                        break
                if usable:
                    stops.append(step)
        if stops.size()>=2:
            waypoints.append(stops)


func rebuild() -> void:
    _buckets.clear()
    blooms.clear()
    var flowers := []
    for id: String in stage.boxes:
        var entry: Dictionary = stage.boxes[id]
        var center := Vector2(entry.center.x,entry.center.z)
        var box: AABB = entry.box
        var radius := Vector2(box.size.x,box.size.z).length()*.5
        var margin := .0
        match entry.kind:
            "house", "shop":
                margin = .389
            "fir", "pear_tree", "cherry_tree", "parasol":
                margin = .31
            "roof", "rose_arch":
                margin = .18
            "door":
                # A swinging leaf extends into the two adjacent cells.
                margin = 1.03
            "flowers", "tulips", "sunflowers":
                var crown: float = stage.nodes[id].mesh.get_aabb().end.y
                flowers.append([id, center, crown])
        # Grow the index by the largest animal envelope. Local tests use the
        # actual radius and orientation, including rotated ledges and eaves.
        var extent := Vector2.ONE*(radius+margin+1.042)
        var lo := _key(center-extent)
        var hi := _key(center+extent)
        var obstacle := [id,entry.inv,box.grow(margin)]
        for z in range(lo.y,hi.y+1):
            for x in range(lo.x,hi.x+1):
                var key := Vector2i(x,z)
                if not _buckets.has(key):
                    _buckets[key] = []
                _buckets[key].append(obstacle)
    for meadow: Vector2 in MEADOWS:
        var best := INF
        var point := Vector3.ZERO
        for patch: Array in flowers:
            var center: Vector2 = patch[1]
            var d := center.distance_squared_to(meadow)
            if d>=best or not _free_bloom(center,patch[0]):
                continue
            best = d
            point = Vector3(center.x,patch[2]+.068,center.y)
        if best<INF:
            blooms.append(point)


func _key(p: Vector2) -> Vector2i:
    return Vector2i((p/CELL).floor())


func _free_bloom(p: Vector2, flower: String) -> bool:
    for bud in blooms:
        if p.distance_squared_to(Vector2(bud.x,bud.z))<12.25:
            return false
    for obstacle: Array in _buckets.get(_key(p),[]):
        if obstacle[0] == flower:
            continue
        var inv: Transform3D = obstacle[1]
        var box: AABB = obstacle[2]
        var at := inv*Vector3(p.x,.0,p.y)
        var size := Vector2(box.size.x,box.size.z)
        var bounds := Rect2(Vector2(box.position.x,box.position.z),size)
        if bounds.grow(.648).has_point(Vector2(at.x,at.z)):
            return false
    return true


static func flight_at(base: Vector3, away: Vector2, t: float) -> Vector3:
    return base+Vector3(away.x*REACH*t*t,LIFT*t,away.y*REACH*t*t)


func flight_clear(base: Vector3, direction: Vector2) -> bool:
    # The chord error of every parabolic segment is below 2.2 cm. A folded
    # bird is .29 m long from its centre and full wings reach .40 m.
    var prev := base
    for i in range(1,7):
        var point := flight_at(base,direction,i*.124)
        var midpoint := prev.lerp(point,.5)
        for obstacle: Array in _buckets.get(_key(Vector2(midpoint.x,midpoint.z)),[]):
            var inv: Transform3D = obstacle[1]
            var box: AABB = obstacle[2]
            if box.grow(FLIGHT_RADIUS).intersects_segment(inv*prev,inv*point)!=null:
                return false
        prev = point
    return true


func landing_near(hero: Vector2, facing: float, side: float) -> Array:
    for choice: Vector2 in [Vector2(1.183,1.411),Vector2(-1.183,1.411),Vector2(.476,1.747),
            Vector2(-.448,1.89),Vector2(1.934,.34),Vector2(-1.944,.33)]:
        var offset := Vector2(choice.x*side,choice.y).rotated(-facing)
        var loc := hero+offset
        if not land.can_walk(loc) or land.ground_height(loc)<-.04 or absf(loc.x)>19.28 or absf(loc.y)>15.24:
            continue
        if near_walker(loc,1.332):
            continue
        var dir := offset.normalized()
        var base := Vector3(loc.x,stage.altitude(loc),loc.y)
        if flight_clear(base,dir):
            return [base,dir]
    return []


func near_walker(loc: Vector2, radius: float) -> bool:
    for entry in stage.visitors.values():
        var pos: Vector3 = entry.actor.position
        if loc.distance_squared_to(Vector2(pos.x,pos.z))<radius*radius:
            return true
    return false
