extends RefCounted
## One worker per conversation or subagent. The game supplies a destination,
## the shared route planner finds the bends and Courtesy sweeps every step.
const Config := preload("res://config/game_config.gd")
const Work = preload("res://runtime/worker_activity.gd")
const Courtesy = preload("res://world/courtesy.gd")
const Attention = preload("res://world/worker_attention.gd")
const FieldProps = preload("res://world/worker_props.gd")
const Outing = preload("res://world/worker_outings.gd")
const ComeToMe = preload("res://world/come_to_me.gd")
const WEB_TURNS := [0., PI*.5, -PI*.5, PI]
const STORAGE := ["shelf","cabinet","case","wall_shelf","basket","display_rack","book_divider","workbench","tea_table"]
const DESKS := ["computer","desk","workbench","table"]
const STATION_ACTIONS := ["search","read","carry","edit","command","reply","tool","plan"]
const PORTABLE_ACTIONS := ["ready","start","think","retry","edit","command","reply","tool","plan","web"]
const FINISHED := ["done","failed","stopping"]
const IDLE := ["","ready","done","failed","stopping"]
## Settings › Agents › Come and find me, shared by every worker. The crew refreshes it.
static var come_to_me := ComeToMe.DEFAULTS.duplicate()
## True while the player can't receive a visit (Flat desktop, editing, free camera, travelling).
## Finish, fail and start visits wait until it clears; questions keep their own behaviour.
static var hold_visits := false
var name := ""
var project := ""
var chat_title := ""
var token := ""
var identity := ""
var session := ""
var parent_session := ""
var subagent := false
var selected := false
var inline_child := false
var agent_kind := ""
var job := 0
var owner := ""
var computer := ""
var source := ""
var model := "otter"
var model_id := ""
var harness := ""
var character_rule := []
var outfit := 0
var palette := -1
var accessory := 0
var tint := 0
var live := ""
var action := ""
var elapsed := .0
var prompt := false
var seeking := false
var window_attention := false
var waving_for_attention := false
var attention_routine := Attention.Routine.NONE
var attention_hand := 0
var attention_air := Vector3.INF
var attention_running := false
var ground_turn := 0
var quiet_until := 0
var reported_until := 0
var reviewed := false
var reading_time := 0.
var dismissed := false
## Come and find me: the player has received this visit (read the result, or stood beside
## the worker for a moment when there is nothing to open), so the worker stops seeking them.
var visited := false
var announcing_start := false
var departure_delay := .0
var passage
var follow_player := false
var aside := false
var snooze_until := 0
var _rest_origin := Vector2.ZERO
var _rest_yaw := .0
var _rest_side := 1.
var _progress_at := Vector2.INF
var _stalled := .0
var look_at := Vector3.INF
var pace := .0
var points := PackedVector2Array()
var pending := false
var goal := Vector2.INF
var route_id := 0
var desired := Vector2.INF
var area := ""
var badge
var props := FieldProps.new()
var outing := Outing.new()
var work_area := ""
enum Entry { LOCAL, OUTSIDE, LATER, CROSSING }
var entry := Entry.LOCAL
var home := Vector2.ZERO
var station := ""
var filename := ""
var source_id := ""
var browser_token := ""
var open_external: Callable
var interaction_label := ""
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
var _taking_walk := false
var _attention_windows: Array[Rect2] = []
var _blocked_attention_spots: Array[Vector2] = []
var _launch_windows: Array[Rect2] = []
var _launch_view := Transform3D.IDENTITY
var _launch_viewport := Rect2()
var _launch_fov := .0
var _greet_time := .0

func is_helper() -> bool:
    return subagent or (not token and not session.is_empty())

## Whether this agent has work in progress.
func working() -> bool:
    return live not in IDLE

func set_aside(world, enabled: bool, until := 0) -> void:
    snooze_until = until
    if aside==enabled: return
    aside = enabled
    _rest_origin = Courtesy._position(world.player)
    _rest_yaw = world.yaw
    var offset := Courtesy._position(world.visitors[name].actor)-_rest_origin
    _rest_side = -1. if offset.rotated(_rest_yaw).x<0. else 1.
    _turn = 0
    _queued.clear()
    if enabled:
        # A question may have brought the visitor in from a different room.
        work_area = world.db.area
        home = _rest_origin+offset
        seeking = false
        _play({"action":"rest","file":filename,"source":source_id})
    else:
        _play({"action":live,"file":filename,"source":source_id})
    reset_route()

func selectable() -> bool:
    return entry==Entry.LOCAL and not dismissed and departure_delay==0. and (not passage or passage.resident or passage.phase<=.31)

func review(visible: bool, dt: float) -> void:
    # Successful replies can be acknowledged by reading. Keep a failed
    # visitor on the island until work resumes or the player dismisses it,
    # but stop seeking the player once they have read what went wrong.
    if live=="failed":
        if visited: return
        reading_time = reading_time+minf(.1,dt) if visible else .0
        if reading_time>=.45: visited = true
        return
    if reviewed or live!="done": return
    reading_time = reading_time+minf(.1,dt) if visible else .0
    if reading_time>=.45: reviewed = true

func status() -> String:
    return "browse" if action=="browse" else live

# A controlled preview can start or stop between activity reports. Remember
# the real task underneath it, including the file of an interrupted action.
func set_browsing(enabled: bool) -> bool:
    if (action=="browse")==enabled: return false
    var step := {"action":"browse" if enabled else live,"file":filename,"source":source_id}
    if _queued:
        step.file = _queued[-1].file
        step.source = _queued[-1].source
        _queued.clear()
    _play(step)
    return true

func push(next: String, needs_reply := false, file := "", item := "") -> void:
    if next!="question" and entry==Entry.LATER and not follow_player: entry = Entry.OUTSIDE
    if next!=live or next not in FINISHED:
        reviewed = false
        reading_time = .0
        departure_delay = .0
    if next!=live and (live in IDLE or next in IDLE or next=="question"):
        # A new moment (a start, a result, a failure, a question) gets its own visit.
        # Progress between working activities keeps the current one.
        visited = false
        _greet_time = .0
        announcing_start = live in IDLE and next not in IDLE and next!="question"
    dismissed = false
    if aside and live=="failed" and next!="failed":
        _play({"action":"rest","file":file,"source":item})
    if (aside and next!="failed") or (action=="browse" and next!="question" and next not in FINISHED):
        live = next
        prompt = needs_reply
        filename = file
        source_id = item
        return
    # Keep a pending read paired with its file even when the command result
    # and a new activity arrive together, before the walk has started.
    var step := {"action":next,"file":file,"source":item}
    if next==live and needs_reply==prompt:
        if _queued: _queued[-1] = step
        elif filename!=file or source_id!=item: _play(step)
        return
    prompt = needs_reply
    live = next
    if next=="failed": seeking = false
    if next in FINISHED or next in ["question","web","ready"] or action in ["","ready","start","think","question","retry","web"] or action in FINISHED:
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
    var continue_outing := _taking_walk and action in PORTABLE_ACTIONS and next in PORTABLE_ACTIONS
    if action=="browse" and next!="browse": props.hide_page()
    filename = step.file
    source_id = step.source
    _reading_delivery = next=="read" and action=="carry"
    action = next
    elapsed = .0
    if continue_outing: return
    _turn = 0
    _taking_walk = false
    reset_route()

func reset_route() -> void:
    points.clear()
    route_id += 1
    station = ""
    outing.clear_stop()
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
    _progress_at = Vector2.INF
    _stalled = .0
    _reached = false
    waving_for_attention = false
    attention_air = Vector3.INF
    attention_running = false
    _reset = true

func _new_plan() -> void:
    attention_running = false
    points.clear()
    route_id += 1
    station = ""
    outing.clear_stop()
    pending = false
    _reset = true
    _blocked = .0
    _progress_at = Vector2.INF
    _stalled = .0
    _reached = false
    desired = Vector2.INF

func _safe(world, guest: Dictionary, point: Vector2, gap: float) -> bool:
    if point.distance_squared_to(Courtesy._position(world.player)) < gap*gap: return false
    if not Courtesy._other_clear(world,guest,point,1.02): return false
    if not seeking:
        # Keep the foreground clear for someone waiting to be picked.
        for other: Dictionary in world.visitors.values():
            if guest.actor==other.actor or not other.actor.visible or not other.has("work") or not other.work.seeking: continue
            var local := (point-Courtesy._position(other.actor)).rotated(world.yaw)
            if absf(local.x)<1.32 and local.y>-.42 and local.y<2.44: return false
    if world.db.outdoors(world.db.area) and not world.bay.can_walk(point): return false
    return world.db.native.can_stand(world.db.area,point,.365)

# Choose a safe entrance when changing rooms, or when a move in builder
# mode covers a resident. Never teleport a visible runner around a barrier.
func enter(world, guest: Dictionary, slot: int, space: Attention = null) -> bool:
    var player := Courtesy._position(world.player)
    var start := Courtesy._position(guest.actor)
    var keep: bool = area.is_empty() and guest.actor.visible
    if keep and _safe(world,guest,start,1.18) and _entry_visible(world,guest,start,space):
        area = world.db.area
        return true
    if not follows_player() and work_area==world.db.area and _safe(world,guest,home,1.18) and _entry_visible(world,guest,home,space):
        guest.passing.place(world,guest,home)
        area = work_area
        return true
    var camera_left := Vector2.LEFT.rotated(-world.yaw)
    for i in range(30):
        var angle := 2.4 * i + (PI if slot%2 else 0.) + .18
        var p := player + camera_left.rotated(angle) * (2.34+.19*float(slot%3)+.48*floorf(i/7.))
        if not _safe(world,guest,p,1.36) or not _entry_visible(world,guest,p,space): continue
        if i<16 and world._try_move(player,p-player,.24).distance_to(p)>.07: continue
        guest.passing.place(world,guest,p)
        guest.actor.rotation.y = (player-p).angle_to(Vector2.DOWN)
        area = world.db.area
        return true
    return false

func _entry_visible(world, guest: Dictionary, at: Vector2, space: Attention) -> bool:
    return not space or space.fits(world,guest.actor,at,Attention.Routine.WAVE,0)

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
        var fixture: String = db.catalog.get(item.kind, {}).get("storage_fixture", "")
        if files:
            if item.kind not in STORAGE and not fixture and not containers.has(id): continue
        elif item.kind not in DESKS: continue
        var anchored: String = item.get("project","")
        if anchored and anchored!=project: continue
        var base: String = db.outermost(id)
        if not world.boxes.has(base): base = id
        var c: Vector3 = world.boxes[base].center
        var score := Vector2(c.x,c.z).distance_to(at)
        if files:
            score -= 256.*int(containers.get(id,0))
            if item.kind in ["cabinet","case"] or fixture=="cabinet": score -= 2.4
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

func _rest_spot(world, guest: Dictionary, at: Vector2) -> Vector2:
    # Anchor the corner once, on this visitor's side of the player. Test
    # standing space and the approach before asking the planner for a route.
    _look = Vector3(_rest_origin.x,guest.actor.position.y+.86,_rest_origin.y)
    var fallback := Vector2.INF
    for side: float in [_rest_side,-_rest_side]:
        for i in 12:
            var index := (i+_turn)%12
            var depth: float = [-1.56,-.38,1.02,-2.63][index%4]
            var offset := Vector2(side*(4.35-.82*floorf(index/4.)),depth)
            var point := _rest_origin+offset.rotated(-_rest_yaw)
            if not _safe(world,guest,point,1.75): continue
            if not fallback.is_finite(): fallback = point
            if world._try_move(at,point-at,.36).distance_to(point)>.09: continue
            var free := true
            for visitor: Dictionary in world.visitors.values():
                if visitor.actor==guest.actor or not visitor.actor.visible: continue
                var loc := Courtesy._position(visitor.actor)
                if loc.distance_to(Geometry2D.get_closest_point_to_segment(loc,at,point))<.99:
                    free = false
                    break
            if free: return point
        if fallback.is_finite(): return fallback
    return at

func _follow_spot(world, guest: Dictionary, player: Vector2) -> Vector2:
    _target_actor = player
    _look = world.player.position + Vector3.UP*1.05
    var rear := Vector2.UP.rotated(-world.player.rotation.y)
    var side := -1. if tint%2 else 1.
    var offsets := [0., .52*side, -.52*side, 1.06*side, -1.06*side, 1.62*side, -1.62*side, PI]
    for i in offsets.size():
        var offset: float = offsets[(i+_turn)%offsets.size()]
        var point := player + rear.rotated(offset)*(1.94+.12*(tint%3))
        if _safe(world,guest,point,1.62) and guest.passing._same_side(world,player,point):
            return point
    return Vector2.INF

func _attention_reserved(world, point: Vector2) -> bool:
    # Agents who receive questions together need their own standing room.
    for visitor: Dictionary in world.visitors.values():
        var worker = visitor.get("work")
        if worker == null or worker == self or not worker.window_attention: continue
        var target: Vector2 = worker.desired
        if not target.is_finite() and (worker.pending or worker.points): target = worker.goal
        if target.distance_squared_to(point) < 1.02 * 1.02: return true
    return false

func _hold_attention(guest: Dictionary, space: Attention) -> void:
    if not waving_for_attention:
        reset_route()
        _reset = false
        _turn = 0
        _reached = true
        waving_for_attention = true
    look_at = space.camera.global_position

func _launch_is_clear(world, guest: Dictionary, point: Vector2) -> bool:
    if _blocked_attention_spots.any(func(blocked: Vector2): return point.distance_squared_to(blocked) < .09):
        return false
    return _safe(world, guest, point, 1.28) and not _attention_reserved(world, point)

func _ready_to_lift(guest: Dictionary, at: Vector2, space: Attention, air: Vector3) -> void:
    _hold_attention(guest, space)
    # The planned point can differ from the last step by a few centimeters.
    # Keep the ascent and the landing directly above the feet that stopped.
    attention_air = Vector3(at.x, air.y, at.y)
    _launch_windows.assign(space.windows)
    _launch_view = space.camera.global_transform
    _launch_viewport = space.viewport
    _launch_fov = space.camera.fov

func _launch_view_moved(space: Attention) -> bool:
    if space.viewport != _launch_viewport or space.windows.size() != _launch_windows.size(): return true
    var camera := space.camera.global_transform
    if camera.origin.distance_squared_to(_launch_view.origin) > .018 \
            or camera.basis.z.dot(_launch_view.basis.z) < .9998 or absf(space.camera.fov - _launch_fov) > .45:
        return true
    for i in _launch_windows.size():
        var frame := space.windows[i]
        var before := _launch_windows[i]
        if frame.position.distance_squared_to(before.position) > 4. or frame.size.distance_squared_to(before.size) > 4.:
            return true
    return false

func land_balloon(actor) -> bool:
    if actor.assignment != "balloon_attention": return false
    var balloons: Attention.Balloons = actor._field.balloons
    if balloons.phase == Attention.Balloons.Phase.DONE:
        actor.set_assignment("")
        return false
    if balloons.land(): reset_route()
    look_at = _launch_view.origin - actor.attention_offset
    return true

func _continue_balloon(world, actor, space: Attention) -> bool:
    if actor.assignment != "balloon_attention": return false
    var balloons: Attention.Balloons = actor._field.balloons
    if balloons.phase >= Attention.Balloons.Phase.DESCEND or not window_attention or not space or not space.visible \
            or not attention_air.is_finite() or world.editing or world.free_cam \
            or not space.allows(Attention.Routine.BALLOONS) or _launch_view_moved(space):
        return land_balloon(actor)
    if balloons.phase == Attention.Balloons.Phase.HOVER and _retry <= .0:
        if not space.balloon_sight(world, actor, attention_air): return land_balloon(actor)
        _retry = .28
    look_at = space.camera.global_position - actor.attention_offset
    return true

func _plan_attention(world, guest: Dictionary, at: Vector2, space: Attention, routine: Attention.Routine) -> bool:
    if routine == Attention.Routine.BALLOONS:
        var airborne := space.balloon_spot(world, guest.actor, func(point: Vector2): return _launch_is_clear(world, guest, point))
        if not airborne.is_finite(): return false
        var point := Vector2(airborne.x, airborne.z)
        reset_route()
        attention_routine = routine
        if point.distance_squared_to(at) < .018:
            _ready_to_lift(guest, at, space, airborne)
        else:
            attention_air = airborne
            desired = point
            _reset = false
            _retry = .21
        return true
    for point: Vector2 in space.spots(world, guest.actor, at, routine):
        if _blocked_attention_spots.any(func(blocked: Vector2): return point.distance_squared_to(blocked) < .09): continue
        if not _safe(world, guest, point, 1.28) or _attention_reserved(world, point): continue
        var hand := space.available_hand(world, guest.actor, point, routine, attention_hand, 8.)
        if hand < 0: continue
        reset_route()
        attention_routine = routine
        attention_hand = hand
        if point.distance_squared_to(at) < .018:
            _hold_attention(guest, space)
            _retry = .28
        else:
            desired = point
            _reset = false
            _retry = .21
        return true
    return false

func _run_from_strike(world, guest: Dictionary, at: Vector2, space: Attention) -> bool:
    var eye := space.camera.global_position
    var forward := (Vector2(eye.x, eye.z) - at).normalized()
    for distance: float in [2.48, 1.84, 1.22, .77]:
        for angle: float in [.0, -.32, .32, -.57, .57]:
            var target := at + forward.rotated(angle) * distance
            if not _safe(world, guest, target, 1.28) or _attention_reserved(world, target): continue
            if not space.fits(world, guest.actor, target, Attention.Routine.WAVE, 0, 6.): continue
            if not space.clear_sight(world, guest.actor, target, Attention.Routine.WAVE, 0): continue
            if not space.clear_sight(world, guest.actor, at.lerp(target, .5), Attention.Routine.WAVE, 0): continue
            var feet := Vector3(target.x, world.altitude(target), target.y)
            if space.camera.unproject_position(feet).y > space.viewport.end.y - 10.: continue
            if world._try_move(at, target - at, .365).distance_to(target) > .08: continue
            reset_route()
            desired = target
            _reset = false
            attention_running = true
            return true
    return false

func _face_viewer(world, guest: Dictionary, at: Vector2, space: Attention) -> bool:
    if not space.visible:
        if not _reset: reset_route()
        return true
    if _attention_windows != space.windows:
        _attention_windows.assign(space.windows)
        _blocked_attention_spots.clear()
        if _reset: _retry = .0
    var routine := attention_routine
    var actor = guest.actor
    var destination := desired if desired.is_finite() else goal
    if attention_running:
        if space.raining and not space.reduced_motion and not _reached and at.distance_to(destination) > .18 \
                and space.fits(world, actor, destination, Attention.Routine.WAVE, 0):
            return false
        # The run ends on the ground. Route back to a clear, repeatable stage.
        reset_route()
    elif actor.assignment == "rain_umbrella" and actor._field.umbrella.finished() \
            and space.raining and not space.reduced_motion and waving_for_attention:
        if _run_from_strike(world, guest, at, space): return false
        # In a very small clearing, take out a new umbrella where we stand.
        actor._field.umbrella.begin()
    if space.allows(routine) and not _reset:
        var check_sight := not waving_for_attention or _retry <= .0
        var arrived := waving_for_attention or _reached or at.distance_squared_to(destination) < .18 * .18
        if routine == Attention.Routine.BALLOONS:
            var air := Vector3(at.x, attention_air.y, at.y) if arrived else attention_air
            if space.balloon_fits(actor, air) and (not check_sight or space.balloon_sight(world, actor, air)):
                if not arrived: return false
                # The last step can still be braking or turning. Commit the
                # column at the actual stopping point on the equip frame.
                _ready_to_lift(guest, at, space, air)
                return true
            if arrived and destination.is_finite(): _blocked_attention_spots.append(destination)
        elif arrived:
            if space.fits(world, actor, at, routine, attention_hand) \
                    and (not check_sight or space.clear_sight(world, actor, at, routine, attention_hand)):
                _hold_attention(guest, space)
                if check_sight: _retry = .28
                return true
        elif space.fits(world, actor, destination, routine, attention_hand):
            return false
    if _reset and _retry > .0: return true
    # Losing one spot does not end a routine that still fits somewhere else.
    if space.allows(routine) and _plan_attention(world, guest, at, space, routine):
        return waving_for_attention
    var choices := [Attention.Routine.UMBRELLA]
    for i in Attention.GROUND.size():
        choices.append(Attention.GROUND[(ground_turn + i) % Attention.GROUND.size()])
    choices.append_array([Attention.Routine.BALLOONS, Attention.Routine.WAVE])
    for next: Attention.Routine in choices:
        if next != routine and space.allows(next) and _plan_attention(world, guest, at, space, next):
            return waving_for_attention
    reset_route()
    _retry = .47 if _blocked_attention_spots.is_empty() else 1.2
    _blocked_attention_spots.clear()
    return true

func _choose(world, guest: Dictionary, at: Vector2, player: Vector2) -> Vector2:
    if aside: return _rest_spot(world,guest,at)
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
    if follows_player(): return _follow_spot(world,guest,player)
    if action=="browse":
        # Keep the worker's heading if there is room. Turn the whole
        # workstation together when furniture or another visitor blocks it.
        # If a nearby seat turned out to be unreachable, set up here instead
        # of retrying the same blocked route for the entire browser session.
        var forward := Vector2.DOWN.rotated(-guest.actor.rotation.y)
        for i in (4 if _turn>0 else 20):
            var point := at if i<4 else at+Vector2.RIGHT.rotated(2.4*i)*(1.+.12*(i-4))
            if not _safe(world,guest,point,1.22): continue
            var offset := forward.rotated(WEB_TURNS[i%4])*FieldProps.SCREEN_AT.z
            var panel := point+offset
            if not _safe(world,guest,panel,1.45): continue
            if world._try_move(point,offset,.31).distance_to(panel)>.12: continue
            _look = Vector3(panel.x,guest.actor.position.y+FieldProps.SCREEN_AT.y,panel.y)
            return point
        _look = guest.actor.position + guest.actor.basis*FieldProps.SCREEN_AT
        return at
    if not _taking_walk and action in STATION_ACTIONS:
        var workplace := _station(world,guest,at)
        if workplace.is_finite(): return workplace
        if action not in ["search","carry"]:
            # Use the field kit here briefly when there is no usable furniture.
            _look = _portable_pose(world,guest,guest.actor.position+guest.actor.global_basis.z)
            return at
    _taking_walk = true
    var stop := outing.choose(world,self,guest,at)
    _look = outing.look
    return stop

func received(result: PackedVector2Array) -> void:
    pending = false
    points = result
    if not points:
        if window_attention: _blocked_attention_spots.append(goal)
        _turn += 1
        _retry = .5 if seeking else (1.65 if _taking_walk and not follows_player() else 1.14)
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
    if _taking_walk and not seeking and not follows_player() and not aside:
        var at := Courtesy._position(guest.actor)
        var next := outing.follow_wildlife(world,self,guest,at)
        if next.is_finite():
            desired = next
            return
        outing.arrived(at)
    _reached = true
    var variation := posmod(identity.hash()+_turn*11,17)/16.
    if outing.seat: _pause = 10.+5.*variation
    elif outing.wildlife: _pause = 4.6+2.3*variation
    elif _taking_walk: _pause = 5.2+3.6*variation
    else: _pause = 7.+3.8*variation
    _pause *= Config.number("world.crew","outing_pause_scale",1.,.25,4.)
    look_at = _look
    if look_at.is_finite() and (action in ["carry","command","tool"] or (action=="read" and not station)):
        look_at = _portable_pose(world,guest,_look)

func _next_stop() -> void:
    _turn += 1
    _taking_walk = not _taking_walk
    _new_plan()

func wants_attention() -> bool:
    if aside or dismissed or Time.get_ticks_msec()<quiet_until: return false
    if live=="question": return come_to_me.question
    # Visits for other moments wait while the player is busy elsewhere.
    if hold_visits: return false
    if visited: return false
    if live=="done": return come_to_me.finishes and not reviewed
    if live=="failed": return come_to_me.fails
    return come_to_me.starts and announcing_start

## A visit with nothing to open (a start, or an in-game chat result) ends once the
## worker has stood beside the player for a moment. App results end when read.
func _greeted(dt: float) -> void:
    if visited or not seeking or not _reached or live=="question": return
    if token and live in FINISHED: return
    _greet_time += dt
    if _greet_time>=3.: visited = true

func follows_player() -> bool:
    return follow_player and not aside and not dismissed and live!="failed"

func wants_entry() -> bool:
    return follows_player() or (not reviewed and wants_attention())

func tick(world,guest: Dictionary,dt: float, space: Attention = null) -> void:
    var at := Courtesy._position(guest.actor)
    var player := Courtesy._position(world.player)
    elapsed += dt
    _retry -= dt
    _pause -= dt
    if _queued and elapsed>=(1.08 if _queued.size()==1 else .62):
        _play(_queued.pop_front())
    _greeted(dt)
    var asking := wants_attention()
    var beside_window := asking and space!=null
    if asking!=seeking or beside_window!=window_attention or (world.db.revision!=_revision and not (aside and _reached)):
        if asking != seeking or beside_window != window_attention:
            attention_routine = Attention.Routine.NONE
            _turn = 0
        _blocked_attention_spots.clear()
        seeking = asking
        window_attention = beside_window
        _revision = world.db.revision
        reset_route()
    guest.target = at
    guest.home = home if area==work_area else at
    pace = .0
    if _continue_balloon(world, guest.actor, space): return
    var following := follows_player() and not seeking
    if world.editing or world.free_cam or (not seeking and not following and (action in FINISHED or action=="question")): return
    if props.island_seat:
        if _reached and _pause<=.0: _next_stop()
        return
    if not following and props.unfolded and (action not in ["browse","rest"] or not _reached): return
    if window_attention and _face_viewer(world,guest,at,space): return
    var visible_side := absf((at-player).rotated(world.yaw).x)>.97 or _reached or goal.distance_squared_to(at)<.085
    if seeking and not window_attention and visible_side and at.distance_to(player)<1.59 and guest.passing._same_side(world,player,at):
        if not _reached: reset_route()
        _reached = true
        look_at = world.player.position + Vector3.UP*1.05
        return
    if following and at.distance_to(player)<(2.48 if _reached else 2.14) and guest.passing._same_side(world,player,at):
        if not _reached: reset_route()
        _reached = true
        _reset = false
        look_at = world.player.position + Vector3.UP*1.05
        return
    if following and props.unfolded:
        # Pack the browser seat before catching up with a moving player.
        _reached = false
        return
    if not pending and not _reset:
        if seeking and (_reached or (not window_attention and player.distance_to(_target_actor)>.64)):
            if _retry<=.0: _new_plan()
        elif following and (_reached or player.distance_to(_target_actor)>.72):
            if _retry<=.0: _new_plan()
        elif _reached and not aside and action!="browse" and _pause<=0.:
            _next_stop()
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
            _retry = .47 if seeking or following else 1.1
            _new_plan()
    if not points: return
    while points and at.distance_to(points[0]) < (.107 if points.size()>1 else .16):
        points.remove_at(0)
    if not points:
        _arrive(world,guest)
        return
    look_at = Vector3.INF
    guest.target = points[0]
    if attention_running: pace = 5.36
    elif window_attention: pace = 2.39
    elif seeking or following: pace = clampf(at.distance_to(player)*1.33,2.85,5.8)
    elif _taking_walk: pace = 1.22+.24*float(posmod(identity.hash(),7))/6.
    else: pace = 1.68
    pace *= Config.number("world.crew","worker_movement_speed",1.,.65,1.5)
    _blocked = _blocked+dt if guest.passing.speed<.13 else .0
    if aside or following or window_attention or action=="browse" or _taking_walk:
        # Side-stepping in a crowd can show nonzero speed while the visitor
        # stays in the same patch. Pick a different destination in that case.
        if at.distance_to(_progress_at)>.42:
            _progress_at = at
            _stalled = .0
        else: _stalled += dt
    var strolling := _taking_walk and not (seeking or following or aside)
    if _blocked>(1.12 if strolling else .56) or _stalled>(1.72 if strolling else .96):
        _turn += 1
        if window_attention: _blocked_attention_spots.append(goal)
        reset_route()
        if strolling: _retry = 1.25
