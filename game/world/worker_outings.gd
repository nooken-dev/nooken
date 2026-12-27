extends RefCounted
## Pick a place to spend time between work stops. Route and collision checks
## stay with the worker and the island's path planner.
const Config := preload("res://config/game_config.gd")
const Courtesy := preload("res://world/courtesy.gd")
const SEATS := ["garden_bench","chair","sofa"]
const LANDMARKS := ["koi_pond","rose_arch","cherry_tree","stone_lantern","windmill","picnic","parasol"]
const TURN := 2.4

var seat := ""
var seat_slot := -1
var wildlife: Node3D
var look := Vector3.INF
var _area := ""
var _origin := Vector2.INF
var _previous := Vector2.INF
var _spotted := Vector2.INF
var _followed := false

func clear_stop() -> void:
    seat = ""
    seat_slot = -1
    wildlife = null
    look = Vector3.INF
    _spotted = Vector2.INF
    _followed = false

func choose(world, work, guest: Dictionary, at: Vector2) -> Vector2:
    if _area!=world.db.area:
        _area = world.db.area
        _previous = Vector2.INF
    _origin = at
    var outside: bool = world.db.outdoors(_area)
    var pattern := posmod(work.identity.hash()+work._turn,5)
    var point := Vector2.INF
    if pattern in [0,3]: point = _choose_seat(world,work,guest,at)
    elif pattern==1 and outside: point = _choose_wildlife(world,work,guest,at)
    elif pattern==2: point = _choose_landmark(world,work,guest,at)
    if point.is_finite(): return point
    var radii := Vector4(11.8,8.7,5.8,3.2) if outside else Vector4(4.6,3.4,2.5,1.65)
    var heading: float = TAU*posmod(work.identity.hash(),32)/32. + TURN*work._turn
    for i in 24:
        point = at+Vector2.RIGHT.rotated(heading+TURN*i)*radii[floori(i/6.)]
        if _clear(world,work,guest,point,2.8 if outside else 1.6): return point
    # In a crowded room, staying put is a better stop than pacing the same gap.
    return at

func arrived(at: Vector2) -> void:
    if at.distance_squared_to(_origin)>2.25: _previous = _origin

func _clear(world, work, guest: Dictionary, point: Vector2, gap: float, shared_seat := "") -> bool:
    var player_gap := Courtesy.SPACE if shared_seat and world.sit==shared_seat else 1.45
    if point.distance_squared_to(_previous)<gap*gap or not work._safe(world,guest,point,player_gap): return false
    for other: Dictionary in world.visitors.values():
        if other.actor==guest.actor or not other.actor.visible or not other.has("work"): continue
        if shared_seat and (other.work.outing.seat==shared_seat or other.work.props.island_seat==shared_seat): continue
        var reserved: Vector2 = Courtesy._position(other.actor)
        if not other.work.seeking:
            if other.work.desired.is_finite(): reserved = other.work.desired
            elif other.work.goal.is_finite() and not other.work._reset and not other.work._reached:
                reserved = other.work.goal
        if point.distance_squared_to(reserved)<gap*gap: return false
    return true

func _seat_free(world, guest: Dictionary, id: String, slot: int) -> bool:
    if world.seat_taken(id,slot,guest.actor): return false
    for other: Dictionary in world.visitors.values():
        if other.actor==guest.actor or not other.actor.visible or not other.has("work"): continue
        if other.work.outing.seat==id and other.work.outing.seat_slot==slot: return false
    return true

func _choose_seat(world, work, guest: Dictionary, at: Vector2) -> Vector2:
    var best := INF
    var result := Vector2.INF
    var brush_clearance: bool = guest.actor.kind == "bramble"
    for id: String in world.boxes:
        var place: Dictionary = world.boxes[id]
        if place.kind not in SEATS: continue
        var pose: Transform3D = place.inv.affine_inverse()
        var surfaces: Array = world.Seating.SURFACES[place.kind]
        for slot in surfaces.size():
            var local: Vector3 = surfaces[slot]
            # Bramble stops far enough forward to unfold a backless seat
            # while the brush still curls away from the hips.
            local.z = place.box.end.z+(1.18 if brush_clearance else .56)
            var front := pose*local
            var point := Vector2(front.x,front.z)
            var distance := at.distance_to(point)
            var score := absf(distance-6.2) - (2. if place.kind=="garden_bench" else .0)
            if distance>15. or score>=best or not _seat_free(world,guest,id,slot): continue
            if not _clear(world,work,guest,point,2.1,"" if brush_clearance else id): continue
            best = score
            result = point
            seat = id
            seat_slot = slot
            look = front+pose.basis.z*1.4+Vector3.UP*.85
    return result

func _choose_landmark(world, work, guest: Dictionary, at: Vector2) -> Vector2:
    var best := INF
    var result := Vector2.INF
    for body: Dictionary in world.boxes.values():
        if body.kind not in LANDMARKS: continue
        var center := Vector2(body.center.x,body.center.z)
        var radius: float = maxf(body.box.size.x,body.box.size.z)*.5+.76
        var distance := at.distance_to(center)
        if distance<4.6 or distance>15.6: continue
        var score := absf(distance-9.4)
        if score>=best: continue
        for turn in [0.,.73,-.73]:
            var point := center+center.direction_to(at).rotated(turn)*radius
            if point.distance_squared_to(at)<12.25 or not _clear(world,work,guest,point,2.8): continue
            best = score
            result = point
            look = body.center
            break
    return result

func _approach(world, work, guest: Dictionary, at: Vector2, target: Vector2) -> Vector2:
    for turn in [0.,.66,-.66]:
        var point := target+target.direction_to(at).rotated(turn)*1.28
        if _clear(world,work,guest,point,2.3): return point
    return Vector2.INF

func _choose_wildlife(world, work, guest: Dictionary, at: Vector2) -> Vector2:
    if not world.ecology.visible or not Config.preferred(world.db.settings,"preferences.world","wildlife",true): return Vector2.INF
    var best := INF
    var result := Vector2.INF
    var animals := []
    animals.append_array(world.ecology.butterflies)
    animals.append_array(world.ecology.birds)
    for animal: Node3D in animals:
        if not animal.is_visible_in_tree(): continue
        var target := Courtesy._position(animal)
        var distance := at.distance_to(target)
        if distance<2.9 or distance>14.7 or distance>=best: continue
        var point := _approach(world,work,guest,at,target)
        if not point.is_finite(): continue
        best = distance
        result = point
        wildlife = animal
        _spotted = target
    return result

# Follow one short hop, then watch. A moving bird never causes a chain of
# rapid replans, and both legs use the same walkable ground as any other stop.
func follow_wildlife(world, work, guest: Dictionary, at: Vector2) -> Vector2:
    if _followed or not wildlife or not wildlife.is_visible_in_tree(): return Vector2.INF
    var target := Courtesy._position(wildlife)
    var distance := at.distance_to(target)
    if distance<2.7 or distance>5.4 or target.distance_squared_to(_spotted)<2.25: return Vector2.INF
    _followed = true
    return _approach(world,work,guest,at,target)
