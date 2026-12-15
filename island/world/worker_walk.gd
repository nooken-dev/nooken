extends RefCounted
## One worker per live job or native app. The game supplies a destination,
## the shared route planner finds the bends and Courtesy sweeps every step.
const Work = preload("res://core/worker_activity.gd")
const Courtesy = preload("res://world/courtesy.gd")
const STORAGE := ["shelf","cabinet","case","wall_shelf","basket","display_rack"]
const DESKS := ["computer","desk","workbench","table"]
const FINISHED := ["done","failed","stopping"]
var name := ""
var project := ""
var chat := ""
var token := ""
var job := 0
var owner := ""
var source := "Pip"
var tint := 0
var live := ""
var action := ""
var elapsed := .0
var prompt := false
var seeking := false
var quiet_until := 0
var reported_until := 0
var retire := -1.
var look_at := Vector3.INF
var pace := .0
var points := PackedVector2Array()
var pending := false
var goal := Vector2.INF
var route_id := 0
var desired := Vector2.INF
var area := ""
var badge
var _look := Vector3.INF
var _revision := -1
var _target_actor := Vector2.INF
var _reset := true
var _pause := .0
var _retry := .0
var _blocked := .0
var _turn := 0
var _queued: Array[String] = []
var _last_station := ""
var _reached := false
var _reading_delivery := false
var _onward := Vector2.INF

func push(next: String, needs_reply := false) -> void:
    if next==live and needs_reply==prompt: return
    prompt = needs_reply
    live = next
    if next in FINISHED or next=="question" or action in ["","start","think","question","retry"] or action in FINISHED:
        _queued.clear()
        _play(next)
        return
    # A CLI can report both a search and its result in the same frame. Show
    # the actual actions briefly in order, without a long backlog of gestures.
    if _queued.size()>=2: _queued.pop_back()
    _queued.append(next)

func _play(next: String) -> void:
    if action==next: return
    _reading_delivery = next=="read" and action=="carry"
    action = next
    elapsed = .0
    _turn = 0
    reset_route()

func reset_route() -> void:
    points.clear()
    route_id += 1
    _onward = Vector2.INF
    pending = false
    pace = .0
    goal = Vector2.INF
    desired = Vector2.INF
    look_at = Vector3.INF
    _look = Vector3.INF
    _target_actor = Vector2.INF
    _pause = .0
    _retry = .0
    _blocked = .0
    _reached = false
    _reset = true

func _new_plan() -> void:
    route_id += 1
    _onward = Vector2.INF
    pending = false
    _reset = true
    _blocked = .0
    _reached = false
    desired = Vector2.INF

func _safe(world, guest: Dictionary, point: Vector2, gap: float) -> bool:
    if point.distance_squared_to(Courtesy._position(world.player)) < gap*gap: return false
    if not Courtesy._other_clear(world,guest,point,1.02): return false
    if not seeking:
        # Keep the foreground clear for someone waiting to be picked.
        for other: Dictionary in world.visitors.values():
            if guest.actor==other.actor or not other.has("work") or not other.work.seeking: continue
            var local := (point-Courtesy._position(other.actor)).rotated(world.yaw)
            if absf(local.x)<1.32 and local.y>-.42 and local.y<2.44: return false
    if world.db.outdoors(world.db.area) and not world.bay.can_walk(point): return false
    return world.db.native.can_stand(world.db.area,point,.365)

# Choose a safe entrance when changing rooms, or when a move in builder
# mode covers a resident. Never teleport a visible runner around a barrier.
func enter(world, guest: Dictionary, slot: int) -> bool:
    var player := Courtesy._position(world.player)
    var start := Courtesy._position(guest.actor)
    var keep: bool = area.is_empty() and guest.actor.visible and start.distance_to(player)<5.5
    if keep and _safe(world,guest,start,1.18):
        area = world.db.area
        return true
    var camera_left := Vector2.LEFT.rotated(-world.yaw)
    for i in range(30):
        var angle := 2.4 * i + (PI if slot%2 else 0.) + .18
        var p := player + camera_left.rotated(angle) * (2.34+.19*float(slot%3)+.48*floorf(i/7.))
        if not _safe(world,guest,p,1.36): continue
        if i<16 and world._try_move(player,p-player,.24).distance_to(p)>.07: continue
        guest.passing.place(world,guest,p)
        guest.actor.rotation.y = (player-p).angle_to(Vector2.DOWN)
        area = world.db.area
        return true
    return false

func _station(world, guest: Dictionary, at: Vector2, player: Vector2) -> Vector2:
    var files := action in ["search","read"]
    var choices: Array = STORAGE if files else DESKS
    var best := INF
    var selected := ""
    for id: String in world.boxes:
        var item: Dictionary = world.db.objects[id]
        if not item.kind in choices: continue
        var anchored: String = item.get("project","")
        if anchored and anchored!=project: continue
        var c: Vector3 = world.boxes[id].center
        var point := Vector2(c.x,c.z)
        if point.distance_squared_to(player)>23.: continue
        var score := point.distance_to(at)*.45 + point.distance_to(player)
        if id==owner: score -= 2.
        elif item.kind=="computer": score -= 1.1
        if id==_last_station and _turn>0: score += 3.
        if score<best:
            selected = id
            best = score
    if not selected: return Vector2.INF
    var obj: Dictionary = world.db.objects[selected]
    var center: Vector3 = world.boxes[selected].center
    var base: String = obj.on if obj.on and world.boxes.has(obj.on) else selected
    var body: Dictionary = world.boxes[base]
    var origin := Vector2(body.center.x,body.center.z)
    var front := Vector2.DOWN.rotated(-world.db.objects[base].yaw)
    var half := Vector2(body.box.size.x,body.box.size.z)*.5
    var areas := [front*(half.y+.75), front.orthogonal()*(half.x+.64), -front.orthogonal()*(half.x+.64),
        front*(half.y+.67)+front.orthogonal()*half.x, front*(half.y+.67)-front.orthogonal()*half.x]
    areas.sort_custom(func(a,b): return (origin+a).distance_squared_to(at)<(origin+b).distance_squared_to(at))
    for offset: Vector2 in areas:
        var here := origin+offset
        if here.distance_to(player)>4.48 or not _safe(world,guest,here,1.22): continue
        _last_station = selected
        _look = center
        return here
    return Vector2.INF

func _choose(world, guest: Dictionary, at: Vector2, player: Vector2) -> Vector2:
    _target_actor = player
    _look = world.player.position + Vector3.UP*1.03
    if seeking:
        # Approach the player's near shoulder. Recheck the line before
        # stopping so a question can never be delivered through a wall.
        var side := signf((at-player).rotated(world.yaw).x)
        if not side: side = -1. if tint%2 else 1.
        for i in 14:
            var angle := -.27 + ceilf(floorf(i*.5)*.5)*.49*(-1. if floori(i*.5)%2 else 1.)
            var direction := Vector2(cos(angle)*side*(-1. if i%2 else 1.),sin(angle))
            var p := player + direction.rotated(-world.yaw) * (1.43 if not world.hands else 1.59)
            if not _safe(world,guest,p,1.16): continue
            if world._try_move(p,player-p,.16).distance_to(player)<.18 or world.sit: return p
        return Vector2.INF
    if action in ["search","read","carry","edit","command","tool","web","reply"] and _turn%2==0:
        var workplace := _station(world,guest,at,player)
        if workplace.is_finite() and (workplace.distance_to(at)>.62 or action not in ["search","carry"]):
            # The player is not a static obstacle in the island map. Bend
            # across the open side of the path before heading to a desk,
            # instead of pushing a folder straight through the player.
            if action=="carry" and _turn==0 and Geometry2D.get_closest_point_to_segment(player,at,workplace).distance_to(player)<1.23:
                var start := (at-player).rotated(world.yaw)
                var end := (workplace-player).rotated(world.yaw)
                if start.x*end.x<0.:
                    var shoulder := signf(end.x)
                    for front: float in [1.48,1.97,-1.52]:
                        var bend := player+Vector2(shoulder*.65,front).rotated(-world.yaw)
                        if _safe(world,guest,bend,1.32) and bend.distance_to(at)<3.7:
                            _onward = workplace
                            return bend
            return workplace
    # A portable project has no prop. Use a nearby patch of clear ground
    # in camera space, leaving the player, their view and the exit clear.
    _look = world.player.position+Vector3.UP*.95
    var side := -1. if (tint+_turn)%2 else 1.
    if action=="carry": side = -signf((at-player).rotated(world.yaw).x)
    for i in 14:
        var offset := Vector2(side*(2.02+float(i%3)*.43),-.74+.47*float(i%4))
        var p := player+offset.rotated(-world.yaw+i*1.79)
        if p.distance_squared_to(at)<1.62: continue
        if _safe(world,guest,p,1.32): return p
    return Vector2.INF

func received(result: PackedVector2Array) -> void:
    pending = false
    points = result
    if not points:
        _turn += 1
        _retry = .5 if seeking else 1.14
        _new_plan()

# Choose a three-quarter stance once when the otter stops. The open
# page or keyboard faces out, and orbiting later does not turn the actor.
func _portable_pose(world, guest: Dictionary, target: Vector3) -> Vector3:
    var origin: Vector3 = guest.actor.position
    var to_target := Vector2(target.x-origin.x,target.z-origin.z).rotated(world.yaw)
    var lean := clampf(to_target.normalized().x,-.74,.74)
    if absf(lean)<.24: lean = -.36 if tint%2 else .36
    var angle := Vector2(lean,sqrt(1.-lean*lean)).rotated(-world.yaw)
    return origin+Vector3(angle.x,.97,angle.y)

func tick(world,guest: Dictionary,dt: float) -> void:
    var at := Courtesy._position(guest.actor)
    var player := Courtesy._position(world.player)
    elapsed += dt
    _retry -= dt
    _pause -= dt
    if _queued and elapsed>=(1.08 if _queued.size()==1 else .62):
        _play(_queued.pop_front())
    var asking := (action=="question" or prompt) and Time.get_ticks_msec()>=quiet_until
    if asking!=seeking or world.db.revision!=_revision:
        seeking = asking
        _revision = world.db.revision
        reset_route()
    guest.target = at
    guest.home = player
    guest.actor.set_assignment("think" if action in ["start","retry"] else ("question" if seeking else ("" if action in ["failed","stopping","question"] else action)))
    pace = .0
    if seeking or action in FINISHED: look_at = world.player.position + Vector3.UP*1.08
    if world.editing or world.free_cam or (not seeking and (action in FINISHED or action=="question")): return
    if _reading_delivery and not seeking and at.distance_to(player)<3.7:
        # Read the folder just picked up before walking back to storage.
        if not look_at.is_finite(): look_at = _portable_pose(world,guest,world.player.position)
        return
    if not seeking and action in ["think","start","retry","plan"] and at.distance_to(player)<3.7:
        look_at = world.player.position + Vector3.UP*.98
        return
    var visible_side := absf((at-player).rotated(world.yaw).x)>.97 or _reached or goal.distance_squared_to(at)<.085
    if seeking and visible_side and at.distance_to(player)<1.59 and guest.passing._same_side(world,player,at):
        if not _reached: reset_route()
        _reached = true
        look_at = world.player.position + Vector3.UP*1.05
        return
    if not pending and not _reset:
        if (seeking and (_reached or player.distance_to(_target_actor)>.64)) or player.distance_to(_target_actor)>3.4:
            if _retry<=.0: _new_plan()
        elif _reached and action in ["search","carry"] and _pause<=0.:
            _turn += 1
            _new_plan()
    if _reset and not pending and _retry<=.0:
        _reset = false
        _retry = .21
        desired = _choose(world,guest,at,player)
        if not desired.is_finite():
            _turn += 1
            _retry = .47 if seeking else 1.1
            _new_plan()
    if not points: return
    while points and at.distance_to(points[0]) < (.107 if points.size()>1 else .16):
        points.remove_at(0)
    if not points:
        if _onward.is_finite():
            desired = _onward
            _onward = Vector2.INF
            return
        _reached = true
        _pause = 1.36 if action=="search" else 2.6
        look_at = _portable_pose(world,guest,_look) if action in ["read","carry","command","tool","web"] else _look
        return
    look_at = Vector3.INF
    guest.target = points[0]
    pace = clampf(at.distance_to(player)*1.33,2.85,5.8) if seeking else (2.34 if action in ["search","carry"] else 1.83)
    _blocked = _blocked+dt if guest.passing.speed<.13 else .0
    if _blocked>.56:
        _turn += 1
        reset_route()
