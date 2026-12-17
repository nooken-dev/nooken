extends Node
## Bind an otter to one specific live conversation or managed app token.
## Only structured activity can create one. Never infer work from an open
## terminal, the active corner, time elapsed or a window title.
const Runner = preload("res://world/worker_walk.gd")
const Activity = preload("res://core/worker_activity.gd")
const Tag = preload("res://ui/worker_tag.gd")
const Apps = preload("res://desktop/linux_apps.gd")
var app
var db
var world
var jobs
var workers := {}
var by_visitor := {}
var _next := 0
var _pending := ""
var _pending_route := 0
var _deadline := 0
var _route_order := 0
var app_revision := 0
var _seen := {}
var _labels: Control
var _occupied := []

func setup(game) -> void:
    app = game
    world = game.stage
    db = game.db
    jobs = game.service
    jobs.work_changed.connect(_on_turn)
    if app.feeds.nested: app.feeds.agent_snapshot.connect(_native_events)
    _labels = Control.new()
    _labels.name = "WorkerTags"
    game.ui.play.add_child(_labels)
    game.ui.play.move_child(_labels,0)
    _labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func for_corner(key: String) -> String:
    var work = workers.get("pip:"+key)
    return work.name if work else ""

func for_app(token: String) -> String:
    var work = workers.get("app:"+token)
    return work.name if work else ""

func _allocate(identity: String) -> Runner:
    var worker := Runner.new()
    _next += 1
    worker.job = -_next
    workers[identity] = worker
    return worker

func _on_turn(key: String) -> void:
    var identity := "pip:"+key
    var work: Runner = workers.get(identity)
    var turn: Dictionary = jobs.turns.get(key,{})
    if not turn:
        if not work or work.retire>=0.: return
        var outcome: Dictionary = jobs.unseen.get(key,{})
        if outcome.get("chat","")!=work.chat: outcome = {}
        if work.prompt and not outcome:
            # Reading a completed reply resolves the invitation.
            work.push("done")
            work.retire = .36
        elif Activity.asks_for_reply(outcome):
            work.push("done",true)
        elif outcome.get("state")=="Done":
            work.push("done")
            work.retire = 3.6
        else:
            work.push("failed")
            work.retire = .36
        return
    if not work: work = _allocate(identity)
    if work.job!=turn.id:
        work.job = turn.id
        work.project = key
        work.chat = turn.task.chat
        work.retire = -1.
        work.live = ""
        work.action = ""
        work.quiet_until = 0
        if app.feeds.nested:
            var s = app.monitors.workspace.sessions
            work.owner = s.desk_id(s.preferred(key))
    work.push(Activity.display(turn))

func _appoint(work: Runner) -> void:
    var primary := not by_visitor.has("otter")
    if primary:
        work.name = "otter"
    else:
        _next += 1
        work.name = "courier"+str(_next)
        var helper: Dictionary = world.add_visitor(work.name,"otter",db.player)
        helper.actor.visible = false
        var colors := [1,2,3]
        for w in by_visitor.values(): colors.erase(w.tint)
        work.tint = colors[0] if colors else 1+(_next%3)
        helper.actor.set_style(work.tint)
    by_visitor[work.name] = work
    work.badge = Tag.new()
    work.badge.setup(_labels,work.name,_talk)
    var guest: Dictionary = world.visitors[work.name]
    guest.work = work
    guest.timer = 0.
    guest.vel = Vector2.ZERO

func _release(identity: String) -> void:
    var work: Runner = workers[identity]
    workers.erase(identity)
    if work.token: app_revision += 1
    if _pending==identity: _pending = ""
    if not work.name: return
    by_visitor.erase(work.name)
    work.badge.hide()
    work.badge.queue_free()
    if app.focus_id=="@"+work.name: app.focus_id=""
    if app.mouse_id=="@"+work.name: app.mouse_id=""
    if work.name!="otter":
        world.remove_visitor(work.name)
        return
    var guest: Dictionary = world.visitors.otter
    guest.erase("work")
    guest.erase("parked")
    guest.actor.set_assignment("")
    guest.home = Vector2(-1.61,3.89)
    guest.target = guest.home
    guest.timer = .5
    guest.vel = Vector2.ZERO
    if not db.outdoors(db.area):
        guest.actor.visible = false
        guest.actor.position = Vector3(guest.home.x,.012,guest.home.y)

func _place(work: Runner, guest: Dictionary, dt: float) -> bool:
    if work.area==db.area and not guest.get("parked",false): return true
    if guest.get("parked",false) and guest.get("place_in",0.)>0. and guest.get("place_area","")==db.area:
        guest.place_in-=dt
        return false
    work.reset_route()
    guest.parked = not work.enter(world,guest,work.tint)
    if guest.parked:
        guest.actor.visible = false
        guest.place_in = 1.3
        guest.place_area = db.area
        work.badge.hide()
        return false
    guest.actor.visible = true
    return true

# The player has a dedicated planner. Couriers take turns on one additional
# cancellable planner. Ignore stale paths across jobs, builds and rooms.
func _routes(order: Array) -> void:
    if _pending:
        var work: Runner = workers.get(_pending)
        if work and work.pending and work.route_id==_pending_route:
            var result = db.native.poll_worker_path()
            if result==null and Time.get_ticks_msec()<_deadline: return
            work.received(result if result is PackedVector2Array else PackedVector2Array())
        _pending = ""
    for i in order.size():
        var idx := (_route_order+i)%order.size()
        var worker: Runner = workers[order[idx]]
        if not worker.desired.is_finite() or worker.pending or worker.area!=db.area: continue
        var guest: Dictionary = world.visitors[worker.name]
        if not guest.actor.visible or guest.get("parked",false): continue
        var at := Vector2(guest.actor.position.x,guest.actor.position.z)
        worker.goal = worker.desired
        worker.desired = Vector2.INF
        var coast: PackedVector2Array = world.footpath._shore if db.outdoors(db.area) else PackedVector2Array()
        var path = db.native.worker_path(db.area,at,worker.goal,.315,coast)
        if path==null:
            worker.pending = true
            _pending = order[idx]
            _pending_route = worker.route_id
            _deadline = Time.get_ticks_msec()+2200
        else: worker.received(path)
        _route_order = (idx+1)%order.size()
        return

func advance(dt: float, animate := true) -> void:
    if not workers: return
    for identity: String in workers.keys():
        var work: Runner = workers[identity]
        if work.reported_until and Time.get_ticks_msec()>=work.reported_until:
            _release(identity)
            continue
        if work.retire>=0.:
            work.retire -= dt
            if work.retire<=0.:
                _release(identity)
                continue
        # External reports must still expire while the island is paused.
        if not animate: continue
        if not work.name: _appoint(work)
        if not work.token and work.live=="question":
            work.quiet_until = jobs.turns.get(work.project,{}).get("quiet_until",0)
        var guest: Dictionary = world.visitors[work.name]
        if _place(work,guest,dt): work.tick(world,guest,minf(dt,.1))
    if animate and workers: _routes(workers.keys())

func _title(work: Runner) -> String:
    return work.source+"   ·   "+db.projects.get(work.project,{}).get("name","Personal")

func _face(actor) -> Rect2:
    var head: Vector3 = actor.head_center()
    var camera: Camera3D = world.camera
    if camera.is_position_behind(head): return Rect2()
    var center := camera.unproject_position(head)
    var radius := center.distance_to(camera.unproject_position(head+camera.global_basis.x*.342))
    var extent := Vector2(radius,radius*.9)
    return Rect2(center-extent,extent*2.)

func covers_worker(rect: Rect2) -> bool:
    for box: Rect2 in _occupied:
        if rect.intersects(box): return true
    return false

func render() -> void:
    _occupied.clear()
    if not by_visitor: return
    _labels.visible = app.mode=="" and not app.busy and not app.monitors.is_focused() and not app.carry.dragging
    if not _labels.visible: return
    # Protect the player's and all visitors' faces before placing the first
    # caption. Head positions include the pose, zoom, camera orbit and seat.
    var heads := {}
    _occupied.append(_face(world.player))
    for name_ in world.visitors:
        var visitor = world.visitors[name_]
        if not visitor.actor.visible: continue
        var face := _face(visitor.actor)
        heads[name_] = face
        _occupied.append(face)
    if app.ui.task_bar.visible: _occupied.append(app.ui.task_bar.get_rect())
    if app.ui.legend.visible: _occupied.append(app.ui.legend.get_rect())
    var target: String = app.interaction_target()
    var list := by_visitor.values()
    if list.size()>1: list.sort_custom(func(a,b):return int(a.seeking)>int(b.seeking))
    for worker: Runner in list:
        var id := "@"+worker.name
        var guest: Dictionary = world.visitors[worker.name]
        if not guest.actor.visible or not guest.passing.selectable() or worker.live in ["stopping","failed"]:
            worker.badge.hide()
            continue
        worker.badge.refresh(worker,_title(worker),target==id)
        var anchor: Vector2 = world.screen_anchor(id)
        worker.badge.project(anchor,heads[worker.name],_occupied,app.ui.screen.size,world.clock)

func _talk(name_: String) -> void:
    if by_visitor.has(name_) and not app.mode and not app.busy:
        app.use_world("@"+name_)

func open(name_: String) -> bool:
    var worker: Runner = by_visitor.get(name_)
    if not worker: return false
    if worker.token:
        var space = app.monitors.workspace
        var info: Dictionary = space.find_window(worker.token)
        if not info or not info.kind in Apps.AGENTS:
            app.toast("That agent window has closed.","agent")
            _release("app:"+worker.token)
            return true
        if space.attach(worker.token) and worker.live=="question":
            worker.quiet_until = Time.get_ticks_msec()+60000
    elif db.projects.get(worker.project,{}).get("chats",{}).has(worker.chat):
        app.modules.studio.prompt.monitor.view_chat(worker.project,worker.chat)
    else: app.open("codex_tasks")
    return true

# Managed clients report only activity categories. A token belongs to a
# particular live app, even while minimized, detached or on a different desk.
func external(info: Dictionary, action: String, reported := false) -> bool:
    if not app.feeds.nested or not info.get("token","") or info.get("kind","") not in Apps.AGENTS or not Apps.running(info): return false
    var identity: String = "app:"+info.token
    if action=="idle":
        if workers.has(identity): _release(identity)
        return true
    if not Activity.LABELS.has(action): return false
    var work: Runner = workers.get(identity)
    if not work: work = _allocate(identity)
    # Reports have no permanent connection. A crashed or disconnected
    # reporter must not leave a worker waiting forever. Native jobs use
    # their own lifetime and do not expire during long tasks.
    work.reported_until = Time.get_ticks_msec()+90000 if reported else 0
    if work.live!=action:
        work.quiet_until = 0
        app_revision += 1
    work.token = info.token
    work.source = Apps.name_of(info)
    var s = app.monitors.workspace.sessions
    work.project = s.corner(info.computer)
    work.owner = s.desk_id(info.computer)
    work.retire = 3.6 if action in Runner.FINISHED else -1.
    work.push(action)
    _seen[info.token] = _seen.get(info.token,-1)
    return true

func reported_activity(token: String) -> String:
    var work: Runner = workers.get("app:"+token)
    return work.live if work else ""

func _native_events(monitors: Array, detached: Array) -> void:
    var live := {}
    for client: Dictionary in monitors+detached:
        if client.get("kind") not in Apps.AGENTS or not Apps.running(client): continue
        var token: String = client.token
        live[token] = true
        var marker = client.get("agent_activity")
        if not marker is Dictionary: continue
        var serial := int(marker.get("serial",0))
        var previous: int = maxi(0,_seen.get(token,0))
        if serial>previous:
            _seen[token] = serial
            var current: String = marker.get("activity","idle")
            # Keep fast tools visible, but never chase for a question that
            # was answered before delivery, or replay an already ended job.
            var recent: Array = marker.get("recent",[])
            if current not in ["question","idle","failed","done"] and serial>previous+1:
                var first := maxi(0,recent.size()-(serial-previous))
                for i in range(recent.size()-2,first-1,-1):
                    if recent[i] in ["done","idle","failed","question"]: break
                    if recent[i] in ["search","edit","command","read","web","tool"]:
                        external(client,recent[i])
                        break
            external(client,current)
    for token: String in _seen.keys():
        if live.has(token): continue
        _seen.erase(token)
        if workers.has("app:"+token): _release("app:"+token)
