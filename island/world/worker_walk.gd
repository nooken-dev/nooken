extends RefCounted
## One worker per live job or native app. The game supplies a destination,
## the shared route planner finds the bends and Courtesy sweeps every step.
const Work = preload("res://core/worker_activity.gd")
const Courtesy = preload("res://world/courtesy.gd")
const STORAGE := ["shelf","cabinet","case","wall_shelf","basket","display_rack","files_drawer","book_divider","workbench","tea_table"]
const DESKS := ["computer","desk","workbench","table"]
const FINISHED := ["done","failed","stopping"]
var name := ""
var project := ""
var chat := ""
var token := ""
var job := 0
var owner := ""
var computer := ""
var source := "Pip (Codex)"
var model := "otter"
var outfit := 0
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
var props := preload("res://world/worker_props.gd").new()
var work_area := ""
var home := Vector2.ZERO
var station := ""
var filename := ""
var source_id := ""
var browser_token := ""
var confirmation := {}
var receipt := {}
var _look := Vector3.INF
var _revision := -1
var _target_actor := Vector2.INF
var _reset := true
var _pause := .0
var _retry := .0
var _blocked := .0
var _turn := 0
var _queued: Array[Dictionary] = []
var _last_station := ""
var _reached := false
var _reading_delivery := false

func push(next: String, needs_reply := false, file := "", item := "") -> void:
    # Keep a pending read paired with its file even when the command result
    # and a new activity arrive together, before the walk has started.
    var step := {"action":next,"file":file,"source":item}
    if next==live and needs_reply==prompt:
        if _queued: _queued[-1] = step
        elif filename!=file or source_id!=item: _play(step)
        return
    prompt = needs_reply
    live = next
    if next in FINISHED or next in ["question","web"] or action=="web" or action in ["","start","think","question","retry"] or action in FINISHED:
        _queued.clear()
        _play(step)
        return
    # A CLI can report both a search and its result in the same frame. Show
    # the actual actions briefly in order, without a long backlog of gestures.
    if _queued.size()>=2: _queued.pop_back()
    _queued.append(step)

func _play(step: Dictionary) -> void:
    var next: String = step.action
    if action==next and filename==step.file and source_id==step.source: return
    filename = step.file
    source_id = step.source
    _reading_delivery = next=="read" and action=="carry"
    action = next
    elapsed = .0
    _turn = 0
    reset_route()

func reset_route() -> void:
    points.clear()
    route_id += 1
    station = ""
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
    points.clear()
    route_id += 1
    station = ""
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
    var keep: bool = area.is_empty() and guest.actor.visible
    if keep and _safe(world,guest,start,1.18):
        area = world.db.area
        return true
    if work_area==world.db.area and _safe(world,guest,home,1.18):
        guest.passing.place(world,guest,home)
        area = work_area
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

# Pick a specific work site, independent of the player's route. A file
# inside a drive inside a case belongs to the outer piece of furniture.
func _station(world, guest: Dictionary, at: Vector2) -> Vector2:
    var db = world.db
    var files := action in ["search","read"]
    var containers := {}
    if files:
        for item: Dictionary in db.objects.values():
            if not item.get("filename",""): continue
            # Follow storage links only. A chest standing on a table is
            # still the object to open, even though we route to the table.
            var base: String = item.id
            for depth in 12:
                var holder: String = db.objects[base].holder
                if not db.objects.has(holder): break
                base = holder
            if not world.boxes.has(base): continue
            var exact: bool = item.id==source_id if source_id else (not filename.is_empty() and item.filename==filename)
            if exact or base!=item.id:
                containers[base] = maxi(containers.get(base,0),2 if exact else 1)
    var choices := []
    for id: String in world.boxes:
        var item: Dictionary = db.objects[id]
        if files:
            if item.kind not in STORAGE and not containers.has(id): continue
        elif item.kind not in DESKS: continue
        var anchored: String = item.get("project","")
        if anchored and anchored!=project: continue
        var base: String = db.outermost(id)
        if not world.boxes.has(base): base = id
        var c: Vector3 = world.boxes[base].center
        var score := Vector2(c.x,c.z).distance_to(at)
        if files:
            score -= 256.*int(containers.get(id,0))
            if item.kind in ["cabinet","files_drawer","case"]: score -= 2.4
        elif id==owner: score -= 48.
        elif item.kind=="computer": score -= 2.5
        if base==_last_station and _turn>0: score += 12.
        choices.append([score,base,id])
    choices.sort_custom(func(a,b):return a[0]<b[0])
    for choice: Array in choices:
        var base: String = choice[1]
        var body: Dictionary = world.boxes[base]
        var origin := Vector2(body.center.x,body.center.z)
        var front := Vector2.DOWN.rotated(-db.objects[base].yaw)
        var half := Vector2(body.box.size.x,body.box.size.z)*.5
        var side := front.orthogonal()
        var reach := front*(half.y+.52)
        var offsets := [reach,reach+side*half.x*.72,reach-side*half.x*.72,
            side*(half.x+.56),-side*(half.x+.56)]
        for j in offsets.size():
            var here: Vector2 = origin+offsets[(j+_turn)%offsets.size()]
            if not _safe(world,guest,here,1.13): continue
            _last_station = base
            station = choice[2]
            _look = world.boxes[choice[2]].center
            return here
    return Vector2.INF

func _choose(world, guest: Dictionary, at: Vector2, player: Vector2) -> Vector2:
    if seeking:
        _target_actor = player
        _look = world.player.position + Vector3.UP*1.03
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
    if action=="web":
        # Set up on clear ground. Leave space for the seat back and the
        # projection. Fix this direction once, even when the camera orbits.
        for i in 20:
            var point := at if i<4 else at+Vector2.RIGHT.rotated(2.4*i)*(1.+.12*(i-4))
            var direction := Vector2(.92 if i%2==0 else -.92,-.392 if i%4<2 else .392).rotated(-world.yaw)
            if not _safe(world,guest,point,1.22): continue
            if not _safe(world,guest,point+direction*1.52,1.45): continue
            if world._try_move(point,direction*1.55,.31).distance_to(point+direction*1.55)>.12: continue
            _look = Vector3(point.x+direction.x,guest.actor.position.y+1.07,point.y+direction.y)
            return point
    elif action in ["search","read","carry","edit","command","reply","tool","plan"]:
        var workplace := _station(world,guest,at)
        if workplace.is_finite(): return workplace
    # A travelling field kit still works where there is no usable furniture.
    _look = _portable_pose(world,guest,guest.actor.position+guest.actor.global_basis.z)
    if action in ["read","command","reply","edit","plan","tool","web"]: return at
    for i in 14:
        var p := home+Vector2.RIGHT.rotated((i+_turn)*2.4)*(1.8+.14*i)
        if p.distance_squared_to(at)>1. and _safe(world,guest,p,1.25): return p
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

func _arrive(world,guest: Dictionary) -> void:
    _reached = true
    _pause = 2.85
    look_at = _look
    if action in ["carry","command","tool"] or (action=="read" and not station):
        look_at = _portable_pose(world,guest,_look)

func wants_attention() -> bool:
    return live=="question" and Time.get_ticks_msec()>=quiet_until

func tick(world,guest: Dictionary,dt: float) -> void:
    var at := Courtesy._position(guest.actor)
    var player := Courtesy._position(world.player)
    elapsed += dt
    _retry -= dt
    _pause -= dt
    if _queued and elapsed>=(1.08 if _queued.size()==1 else .62):
        _play(_queued.pop_front())
    var asking := wants_attention()
    if asking!=seeking or world.db.revision!=_revision:
        seeking = asking
        _revision = world.db.revision
        reset_route()
    guest.target = at
    guest.home = home if area==work_area else at
    pace = .0
    if world.editing or world.free_cam or (not seeking and (action in FINISHED or action=="question")): return
    if props.unfolded and (action!="web" or not _reached): return
    if not seeking and action in ["think","start","retry"]:
        return
    var visible_side := absf((at-player).rotated(world.yaw).x)>.97 or _reached or goal.distance_squared_to(at)<.085
    if seeking and visible_side and at.distance_to(player)<1.59 and guest.passing._same_side(world,player,at):
        if not _reached: reset_route()
        _reached = true
        look_at = world.player.position + Vector3.UP*1.05
        return
    if not pending and not _reset:
        if seeking and (_reached or player.distance_to(_target_actor)>.64):
            if _retry<=.0: _new_plan()
        elif _reached and action=="search" and _pause<=0.:
            _turn += 1
            _new_plan()
    if _reset and not pending and _retry<=.0:
        _reset = false
        _retry = .21
        station = ""
        desired = _choose(world,guest,at,player)
        if desired.distance_squared_to(at)<.018:
            desired = Vector2.INF
            _arrive(world,guest)
            return
        if not desired.is_finite():
            _turn += 1
            _retry = .47 if seeking else 1.1
            _new_plan()
    if not points: return
    while points and at.distance_to(points[0]) < (.107 if points.size()>1 else .16):
        points.remove_at(0)
    if not points:
        _arrive(world,guest)
        return
    look_at = Vector3.INF
    guest.target = points[0]
    pace = clampf(at.distance_to(player)*1.33,2.85,5.8) if seeking else (2.34 if action in ["search","carry"] else 1.83)
    _blocked = _blocked+dt if guest.passing.speed<.13 else .0
    if _blocked>.56:
        _turn += 1
        reset_route()
