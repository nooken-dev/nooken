extends RefCounted
## The same transformed bounds Stage uses for picking. Occupancy changes only
## after a committed placement, so visiting an island full of props stays cheap.

const MEADOWS := [Vector2(-2.4, 4.3), Vector2(-11.2, 1.9), Vector2(4., -4.8),
    Vector2(4., 9.3), Vector2(-7.2, -8.6), Vector2(14., 3.)]
const FLIGHT_RADIUS := .52
const REACH := 5.6
const LIFT := 10.4
const BEACHES := [Vector2(4.63,4.99),Vector2(1.72,2.01),Vector2(6.04,6.41)]
const CELL := 3.
const PATCH_SPACING := 2.65

var land
var stage
var waypoints: Array[PackedVector2Array] = []
var blooms: Array[Vector3] = []
var ant_trails: Array[Vector3] = []
var cricket_sites: Array[Vector3] = []
var ladybird_sites: Array[Vector3] = []
var _stones := PackedVector2Array()
var _buckets := {}


func setup(world: Node3D) -> void:
    stage = world
    land = stage.bay
    _beaches()


# The shore is permanently outside the build area. Sample the same ground
# function as the player and stay away from the jetty and beach details.
func _beaches() -> void:
    for decor in land._seascape.get_children():
        if decor is MultiMeshInstance3D and (decor.name.begins_with("Shingle") or decor.name.begins_with("Starfish")):
            for index in decor.multimesh.instance_count:
                var pos: Vector3 = decor.multimesh.get_instance_transform(index).origin
                _stones.append(Vector2(pos.x,pos.z))
    for span: Vector2 in BEACHES:
        var stops := PackedVector2Array()
        for i in 19:
            var angle := lerpf(span.x,span.y,i/18.)
            var edge: Vector2 = land._coast(angle)
            var outward := edge.normalized()
            var sand: float = land._beach_width(angle)
            for depth: float in [.39,.56,.71]:
                var pos := edge+outward*sand*depth
                if (absf(pos.x)>19.6 or absf(pos.y)>15.6) and land.can_walk(pos) and _clear_sand(pos):
                    stops.append(pos)
        if stops.size()>=2:
            waypoints.append(stops)


func _clear_sand(at: Vector2) -> bool:
    for stone in _stones:
        if stone.distance_squared_to(at)<.116:
            return false
    return true


func shore_step(from: Vector2, to: Vector2) -> bool:
    return _clear_sand(from.lerp(to,.34)) and _clear_sand(from.lerp(to,.67))


func rebuild() -> void:
    _buckets.clear()
    blooms.clear()
    ant_trails.clear()
    cricket_sites.clear()
    ladybird_sites.clear()
    var flowers := []
    for id: String in stage.boxes:
        var entry: Dictionary = stage.boxes[id]
        var center := Vector2(entry.center.x,entry.center.z)
        var box: AABB = entry.box
        var radius := Vector2(box.size.x,box.size.z).length()*.5
        var margin := .0
        # A packed plant is a parcel. Keep its obstacle bounds, but it has
        # no flower mesh or canopy until it is unpacked again.
        var kind: String = "" if entry.packed else entry.kind
        match kind:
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
        # Separate territories, independent of which flower is nearest.
        # Moving a planter shouldn't move a whole group of animals with it.
        # Radii cover the entire motion plus the reach of the largest model.
        _ground_site(meadow,meadow.x,.73,ant_trails)
        _ground_site(meadow,meadow.y+2.1,.72,cricket_sites)
        _ground_site(meadow,-meadow.x-1.4,.53,ladybird_sites)


func _ground_site(meadow: Vector2, bearing: float, clearance: float, sites: Array[Vector3]) -> void:
    for i in 84:
        var center := meadow+Vector2.from_angle(bearing+i*2.4)*sqrt(1.+.79*i)
        if not _free_at(center,"",clearance) or not _grass_patch(center,clearance):
            continue
        sites.append(Vector3(center.x,stage.altitude(center),center.y))
        return


func _grass_patch(center: Vector2, clearance: float) -> bool:
    for sites: Array in [ant_trails,cricket_sites,ladybird_sites]:
        for site: Vector3 in sites:
            if center.distance_squared_to(Vector2(site.x,site.z))<PATCH_SPACING*PATCH_SPACING:
                return false
    return _grass_tiles(center,clearance)


# A startled cricket can leave its patch. Check the full jump before takeoff,
# including room for its antennae between samples and a gap around other bugs.
func cricket_lane(home: Vector3, start: Vector2, end: Vector2) -> bool:
    for sites: Array in [ant_trails,cricket_sites,ladybird_sites]:
        for site: Vector3 in sites:
            if site == home: continue
            var center := Vector2(site.x,site.z)
            if center.distance_squared_to(Geometry2D.get_closest_point_to_segment(center,start,end))<1.55*1.55:
                return false
    var steps := maxi(1,ceili(start.distance_to(end)/.28))
    for i in range(steps+1):
        var p := start.lerp(end,float(i)/steps)
        if not _free_at(p,"",.36) or not _grass_tiles(p,.36):
            return false
    return true


func _grass_tiles(center: Vector2, clearance: float) -> bool:
    # Check every tile the path can cross, including streams with level banks.
    var lo := (center-Vector2.ONE*clearance).floor()
    var hi := (center+Vector2.ONE*clearance).floor()
    if lo.x < -19 or hi.x >= 19 or lo.y < -15 or hi.y >= 15:
        return false
    for z in range(lo.y,hi.y+1):
        for x in range(lo.x,hi.x+1):
            var tile = stage.db.tiles.get("%s:%d:%d" % [stage.db.area,x,z])
            if tile and tile.kind != "meadow":
                return false
    return true


func _key(p: Vector2) -> Vector2i:
    return Vector2i((p/CELL).floor())


func _free_bloom(p: Vector2, flower: String) -> bool:
    for bud in blooms:
        if p.distance_squared_to(Vector2(bud.x,bud.z))<12.25:
            return false
    return _free_at(p,flower,.745)


func _free_at(p: Vector2, except: String, radius: float) -> bool:
    for obstacle: Array in _buckets.get(_key(p),[]):
        if obstacle[0] == except:
            continue
        var inv: Transform3D = obstacle[1]
        var box: AABB = obstacle[2]
        var at := inv*Vector3(p.x,.0,p.y)
        var size := Vector2(box.size.x,box.size.z)
        var bounds := Rect2(Vector2(box.position.x,box.position.z),size)
        if bounds.grow(radius).has_point(Vector2(at.x,at.z)):
            return false
    return true


static func flight_at(base: Vector3, away: Vector2, t: float) -> Vector3:
    return base+Vector3(away.x*REACH*t*t,LIFT*t,away.y*REACH*t*t)


func flight_clear(base: Vector3, direction: Vector2) -> bool:
    # The chord error of every parabolic segment is below 2.2 cm. A folded
    # bird is .29 m long from its centre and full wings reach .40 m.
    var prev := base
    for i in range(1,9):
        var point := flight_at(base,direction,i*.125)
        var midpoint := prev.lerp(point,.5)
        for obstacle: Array in _buckets.get(_key(Vector2(midpoint.x,midpoint.z)),[]):
            var inv: Transform3D = obstacle[1]
            var box: AABB = obstacle[2]
            if box.grow(FLIGHT_RADIUS).intersects_segment(inv*prev,inv*point)!=null:
                return false
        prev = point
    return true


func landing_near(hero: Vector2, facing: float, rng: RandomNumberGenerator, recent: PackedVector2Array) -> Array:
    var fallback := []
    for attempt in 18:
        var angle := rng.randf_range(-1.35,1.35)-facing
        var dir := Vector2.from_angle(PI*.5+angle)
        var offset := dir*rng.randf_range(1.52,2.6)
        var loc := hero+offset
        if not land.can_walk(loc) or land.ground_height(loc)<-.04 or absf(loc.x)>19.28 or absf(loc.y)>15.24:
            continue
        if near_walker(loc,1.332):
            continue
        var base := Vector3(loc.x,stage.altitude(loc),loc.y)
        if flight_clear(base,dir):
            var repeated := false
            for point in recent:
                if point.distance_squared_to(loc)<.56:
                    repeated = true
                    break
            if not repeated:
                return [base,dir]
            if fallback.is_empty():
                fallback = [base,dir]
    return fallback


func near_walker(loc: Vector2, radius: float) -> bool:
    return nearest_walker(loc,Vector2.INF,radius).is_finite()


func nearest_walker(loc: Vector2, watcher: Vector2, radius: float) -> Vector2:
    var distance_to_hero := loc.distance_squared_to(watcher)
    var best := minf(radius*radius,distance_to_hero)
    var nearest := watcher if distance_to_hero<radius*radius else Vector2.INF
    var people: Dictionary = stage.visitors
    for id: String in people:
        var actor: Node3D = people[id].actor
        var pos := Vector2(actor.position.x,actor.position.z)
        var distance := loc.distance_squared_to(pos)
        if distance<best and actor.visible:
            best = distance
            nearest = pos
    return nearest
