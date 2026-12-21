extends Node
## Bind a character to one specific live conversation or managed app token.
## Only structured activity can create one. Never infer work from an open
## terminal, the active corner, time elapsed or a window title.
const Runner = preload("res://world/worker_walk.gd")
const Attention = preload("res://world/worker_attention.gd")
const Door = preload("res://world/visitor_door.gd")
const Activity = preload("res://runtime/worker_activity.gd")
const Config = preload("res://config/game_config.gd")
const Appearance = preload("res://world/worker_appearance.gd")
const CharacterRules = preload("res://world/character_rules.gd")
const Tag = preload("res://ui/worker_tag.gd")
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
var app
var db
var world
var jobs
var workers := {}
var by_visitor := {}
var observed_characters := {}
var _next := 0
var _pending := ""
var _pending_route := 0
var _deadline := 0
var _route_order := 0
var _visitor_paths := {}
var _visitor_path := {}
var _visitor_turn := true
var _ground_turn := 0
var app_revision := 0
var _seen := {}
var _archived := {}
var _opening := {}
var _parent_open := {}
var _labels: Control
var _occupied := []
var _window_rects: Array[Rect2] = []
var _door := Door.new()
var _area := ""

func setup(game) -> void:
    app = game
    world = game.stage
    db = game.db
    jobs = game.service
    _area = db.area
    world.regenerated.connect(_room_changed)
    app.pages["worker_menu"] = _menu
    jobs.work_changed.connect(_on_turn)
    app.feeds.agent_snapshot.connect(_native_events)
    app.screen_change.connect(func(_from,_to): _parent_open = {})
    _labels = Control.new()
    _labels.name = "WorkerTags"
    game.ui.play_world.add_child(_labels)
    _labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func for_corner(key: String) -> String:
    var work = workers.get("pip:"+key)
    return work.name if work else ""

func for_app(token: String) -> String:
    var work := _representative(token)
    return work.name if work else ""

func _app_key(token: String, session: String) -> String:
    return "app:"+token+(":"+session if session else "")

func _allocate(identity: String) -> Runner:
    var worker := Runner.new()
    _next += 1
    worker.identity = identity
    worker.job = -_next
    workers[identity] = worker
    return worker

func _on_turn(key: String) -> void:
    var identity := "pip:"+key
    var work: Runner = workers.get(identity)
    var turn: Dictionary = jobs.turns.get(key,{})
    _pip_helpers(key,turn)
    if _archived.has(identity):
        if not turn or turn.id==_archived[identity]: return
        _archived.erase(identity)
    if not turn:
        if not work or work.dismissed: return
        work.confirmation = {}
        work.props.hide_page()
        work.browser_token = ""
        # The task service marks individual chats read. Opening another
        # conversation in this project must not dismiss this one.
        for outcome: Dictionary in jobs.updates(key):
            if outcome.chat!=work.chat: continue
            match outcome.state:
                "Done": work.push("done",Activity.asks_for_reply(outcome))
                "Failed": work.push("failed")
                "Stopped":
                    work.push("stopping")
                    work.reviewed = true
            return
        if work.live!="failed" or not _has_chat(work): work.reviewed = true
        return
    if not work: work = _allocate(identity)
    var provider: String = turn.task.get("provider","codex")
    var claude := provider=="claude"
    if work.name and work.chat_provider!=provider:
        _release(identity)
        work = _allocate(identity)
    if work.job!=turn.id:
        work.chat_provider = provider
        if not work.name: work.model = "puffin" if claude else "otter"
        work.source = "Claude Code" if claude else "Pip (Codex)"
        if work.aside: work.set_aside(world,false)
        if not work.name or work.area!=db.area: work.work_area = ""
        work.filename = ""
        work.source_id = ""
        work.browser_token = ""
        work.job = turn.id
        work.project = key
        work.chat = turn.task.chat
        work.dismissed = false
        work.live = ""
        work.action = ""
        work.quiet_until = 0
        if app.feeds.nested:
            var s = app.monitors.workspace.sessions
            work.computer = s.preferred(key)
            work.owner = s.desk_id(work.computer)
    _identify(work,turn.task,provider)
    var action := Activity.display(turn)
    var step: Dictionary = turn.steps.back() if turn.get("steps",[]) else {}
    var file: String = step.get("file","") if action=="read" else ""
    var source := _agent_source(step.source) if action=="read" and step.has("source") else {}
    var item: String = source.get("id","")
    work.browser_token = browser_for(work.computer,step.browser) if action=="web" and step.has("browser") else ""
    work.confirmation = Activity.confirmation(turn)
    work.push(action,false,file,item)

# Pip's delegated work is displayed inside the parent chat. It has its own
# visitor and props, but never inherits the parent's answer controls.
func _pip_helpers(key: String, turn: Dictionary) -> void:
    var helpers: Dictionary = turn.get("subagents",{})
    var prefix := "helper:"+key+":"
    for work: Runner in workers.values():
        if work.token or not work.is_helper() or work.project!=key or work.dismissed: continue
        if not turn and work.live=="failed" and _has_chat(work): continue
        var step: Dictionary = helpers.get(work.session,{}) if work.job==turn.get("id",0) else {}
        if turn.get("stopping",false) or not Activity.helper_visible(step.get("activity","")):
            _dismiss(work)
    for identity: String in _archived.keys():
        if identity.begins_with(prefix) and _archived[identity]!=turn.get("id",0):
            _archived.erase(identity)
    if not turn or turn.stopping: return
    for id: String in helpers:
        var step: Dictionary = helpers[id]
        var action: String = step.get("activity","")
        var identity := prefix+str(turn.id)+":"+id
        if not Activity.helper_visible(action) or _archived.has(identity): continue
        var work: Runner = workers.get(identity)
        if not work:
            work = _allocate(identity)
            work.job = turn.id
            work.project = key
            work.chat = turn.task.chat
            work.session = id
            work.source = "Pip · Subagent "+id
            if app.feeds.nested:
                var s = app.monitors.workspace.sessions
                work.computer = s.preferred(key)
                work.owner = s.desk_id(work.computer)
        _identify(work,step,turn.task.get("provider","codex"))
        work.browser_token = browser_for(work.computer,step.browser) if action=="web" and step.has("browser") else ""
        var source := _agent_source(step.source) if action=="read" and step.has("source") else {}
        work.push(action,false,step.get("file",""),source.get("id",""))

func _identify(work: Runner, record: Dictionary, fallback: String, role_changed := false) -> void:
    var model_id := Appearance.identifier(record.get("model",""))
    if not model_id or model_id.to_lower() in ["codex","claude","default"]: model_id = work.model_id
    var harness := Appearance.identifier(record.get("harness",""))
    if not harness: harness = work.harness if work.harness else fallback
    if not role_changed and work.model_id==model_id and work.harness==harness: return
    work.model_id = model_id
    work.harness = harness
    var target := CharacterRules.target(work)
    if not observed_characters.has(target.app): observed_characters[target.app] = {"models":{},"runtimes":{}}
    var observed: Dictionary = observed_characters[target.app]
    if target.model: observed.models[target.model] = true
    if target.runtime: observed.runtimes[target.runtime] = true
    if work.name: _dress(work,world.visitors[work.name].actor)

func _dress(work: Runner, actor) -> void:
    var look := Appearance.outfit(work,by_visitor.values())
    work.palette = look.x
    work.accessory = look.y
    actor.set_agent_outfit(look.x,look.y)

func _appoint(work: Runner) -> void:
    var parent: Runner
    if work.is_helper() and (not work.token or work.parent_session):
        parent = workers.get(_app_key(work.token,work.parent_session) if work.token else "pip:"+work.project)
    var visitors := by_visitor.values()
    var rule := CharacterRules.match_rule(CharacterRules.active(db.settings),CharacterRules.target(work))
    if rule:
        work.character_rule = CharacterRules.key(rule)
        work.model = CharacterRules.choose(rule,work.character_rule,visitors)
    else:
        var parent_animal := work.model
        if parent: parent_animal = parent.model if parent.name else Appearance.preferred_animal(parent)
        work.model = Appearance.animal(work,parent_animal,visitors)
    var primary := work.model=="otter" and work.chat_provider=="codex" and not by_visitor.has("otter")
    if primary:
        work.name = "otter"
    else:
        _next += 1
        work.name = "courier"+str(_next)
        # Keep the window's base trim independent of the live wardrobe.
        var free := [0,1,2,3] if work.token else [1,2,3]
        for w: Runner in by_visitor.values():
            if w.model==work.model: free.erase(w.outfit)
        if free and not work.outfit in free: work.outfit = free.front()
        if not work.token: work.tint = work.outfit
        var helper: Dictionary = world.add_visitor(work.name,work.model,db.player,work.outfit)
        if work.model=="puffin": helper.actor.equip_notebook()
        helper.actor.visible = false
    by_visitor[work.name] = work
    work.badge = Tag.new()
    work.badge.setup(_labels,work.name,_talk)
    work.badge.context_requested.connect(options)
    var guest: Dictionary = world.visitors[work.name]
    _dress(work,guest.actor)
    guest.work = work
    guest.timer = 0.
    guest.vel = Vector2.ZERO

func _release(identity: String) -> void:
    var work: Runner = workers[identity]
    _door.cancel(work)
    if work.passage: work.passage.clear()
    work.props.clear(world)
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
    guest.actor.set_agent_outfit(-1,0)
    guest.home = Vector2(-1.61,3.89)
    guest.target = guest.home
    guest.timer = .5
    guest.vel = Vector2.ZERO
    if not guest.actor.visible or work.area!=db.area or not db.outdoors(db.area):
        guest.actor.visible = db.outdoors(db.area)
        guest.actor.position = Vector3(guest.home.x,.012,guest.home.y)
        if guest.actor.visible: guest.passing.place(world,guest,world.free_spot(db.area,guest.home))

func _room_changed() -> void:
    # Both walking through a door and map travel rebuild the stage. Moving
    # furniture does too, but must not reset an invitation or ring again.
    if db.area==_area: return
    _area = db.area
    _door.clear()
    for work: Runner in workers.values():
        if work.name:
            var guest: Dictionary = world.visitors[work.name]
            _park(work,guest)
            # A visitor can still be visible partway through a doorway.
            guest.actor.hide()
        var following: bool = work.follows_player() or work.wants_attention() or work.work_area!=db.area
        work.entry = Runner.Entry.OUTSIDE if following and not db.outdoors(db.area) else Runner.Entry.LOCAL

func _park(work: Runner, guest: Dictionary) -> void:
    if guest.get("parked",false): return
    if work.area==work.work_area:
        work.home = Vector2(guest.actor.position.x,guest.actor.position.z)
    work.props.clear(world)
    if work.passage:
        work.passage.clear()
        work.passage = null
    work.reset_route()
    guest.actor.hide()
    guest.actor.set_assignment("")
    guest.parked = true
    guest.place_in = 0.
    work.badge.hide()

func _place(work: Runner, guest: Dictionary, dt: float, island: bool) -> bool:
    if work.entry!=Runner.Entry.LOCAL and (work.follows_player() or (work.live=="question" and not work.aside)):
        _park(work,guest)
        if island and work.entry!=Runner.Entry.LATER and work.wants_entry():
            _door.visit(app,work,guest,minf(dt,.066))
        return false
    if work.work_area and work.work_area!=db.area and not work.wants_attention() and not work.follows_player():
        _park(work,guest)
        if not db.outdoors(db.area) and work.entry==Runner.Entry.LOCAL: work.entry = Runner.Entry.OUTSIDE
        return false
    if work.work_area and work.area==db.area and not guest.get("parked",false): return true
    if guest.get("parked",false) and guest.get("place_in",0.)>0. and guest.get("place_area","")==db.area:
        guest.place_in-=dt
        return false
    work.props.clear(world)
    work.reset_route()
    guest.parked = not work.enter(world,guest,work.tint)
    if guest.parked:
        guest.actor.visible = false
        guest.place_in = 1.3
        guest.place_area = db.area
        work.badge.hide()
        return false
    work.entry = Runner.Entry.LOCAL
    guest.actor.visible = true
    if not work.passage:
        work.passage = world.vanish.visit(guest.actor,work.name=="otter" and db.outdoors(db.area),false)
    if not work.work_area or work.follows_player():
        work.work_area = db.area
        work.home = Vector2(guest.actor.position.x,guest.actor.position.z)
    return true

# The player has a dedicated planner. Couriers and other visitors take turns
# using the other one. Ignore stale paths across jobs, builds and rooms.
func request_visitor_path(id: String, from: Vector2, to: Vector2, radius: float, done: Callable) -> void:
    _visitor_paths[id] = {"area": db.area, "revision": db.revision, "from": from, "to": to, "radius": radius, "done": done}

func cancel_visitor_path(id: String) -> void:
    _visitor_paths.erase(id)

func _deliver_visitor_path(request: Dictionary, points: PackedVector2Array) -> void:
    if request.done.is_valid():
        request.done.call(points if request.area == db.area and request.revision == db.revision else PackedVector2Array())

func _next_visitor_path() -> bool:
    if not _visitor_paths: return false
    var id: String = _visitor_paths.keys().front()
    var request: Dictionary = _visitor_paths[id]
    _visitor_paths.erase(id)
    if not request.done.is_valid(): return false
    if request.area != db.area or request.revision != db.revision:
        _deliver_visitor_path(request, PackedVector2Array())
        return false
    var coast: PackedVector2Array = world.footpath._shore if db.outdoors(db.area) else PackedVector2Array()
    var points = db.native.worker_path(request.area, request.from, request.to, request.radius, coast)
    if points == null:
        _visitor_path = request
        _deadline = Time.get_ticks_msec() + 2200
    else: _deliver_visitor_path(request, points)
    _visitor_turn = false
    return true

func _routes(order: Array) -> void:
    if _pending:
        var work: Runner = workers.get(_pending)
        if work and work.pending and work.route_id==_pending_route:
            var result = db.native.poll_worker_path()
            if result==null and Time.get_ticks_msec()<_deadline: return
            work.received(result if result is PackedVector2Array else PackedVector2Array())
        _pending = ""
    if _visitor_path:
        var points = db.native.poll_worker_path()
        if points == null and Time.get_ticks_msec() < _deadline: return
        _deliver_visitor_path(_visitor_path, points if points != null else PackedVector2Array())
        _visitor_path = {}
    if _visitor_turn and _next_visitor_path(): return
    for i in order.size():
        var idx := (_route_order+i)%order.size()
        var worker: Runner = workers[order[idx]]
        if not worker.name or worker.dismissed or not worker.desired.is_finite() or worker.pending or worker.area!=db.area: continue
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
        _visitor_turn = true
        return
    _next_visitor_path()

func _foreground() -> String:
    if app.mode or app.busy: return ""
    var slot: int = app.feeds.active
    if slot<0 or app.monitors.selected!=slot or app.monitors.mode!=app.monitors.Mode.USE: return ""
    var space = app.monitors.workspace
    if app.feeds.nested and (space.palette.visible or space.hidden(slot)): return ""
    if not app.feeds.texture(slot): return ""
    if not app.get_window().has_focus() and not app.force_input: return ""
    return app.feeds.info(slot).get("token","")

func _dismiss(work: Runner) -> void:
    if work.token: app_revision += 1
    work.props.hide_page()
    work.browser_token = ""
    work.reported_until = 0
    work.follow_player = false
    work.dismissed = true
    work.seeking = false
    work.confirmation = {}
    work.reset_route()

func _aside(work: Runner, enabled: bool, until := 0) -> void:
    work.set_aside(world,enabled,until)
    if work.token: app_revision += 1

func _follow(work: Runner, enabled: bool) -> void:
    work.follow_player = enabled
    if enabled and work.aside: _aside(work,false)
    var guest: Dictionary = world.visitors[work.name]
    work.props.clear(world)
    work.work_area = db.area
    work.home = Vector2(guest.actor.position.x,guest.actor.position.z)
    work.reset_route()
    work.departure_delay = 0.
    app.toast(work.source+(" is following you" if enabled else " stopped following"),"agent")

func _arrive(work: Runner, dt: float) -> void:
    if work.passage and work.passage.advance(dt,false):
        work.passage.clear()
        work.passage = null

func _depart(identity: String, work: Runner, dt: float) -> void:
    if not work.name:
        _release(identity)
        return
    var guest: Dictionary = world.visitors[work.name]
    if work.area!=db.area or guest.get("parked",false) or not guest.actor.visible:
        _release(identity)
        return
    work.badge.hide()
    guest.target = Vector2(guest.actor.position.x,guest.actor.position.z)
    work.pace = .0
    if not work.passage:
        work.props.clear(world)
        guest.actor.set_assignment("")
        work.passage = world.vanish.visit(guest.actor,work.name=="otter" and db.outdoors(db.area),true)
    if work.passage.advance(dt,true): _release(identity)

func advance(dt: float, animate := true) -> void:
    if not workers:
        if animate: _routes([])
        return
    var foreground := _foreground()
    var showing_world: bool = animate and not app.mode and not app.busy \
        and (app.force_input or app.get_window().mode!=Window.MODE_MINIMIZED) \
        and not world.flight.active and not (app.feeds.nested and app.monitors.workspace.palette.visible)
    var island: bool = showing_world and not app.monitors.is_focused()
    _window_rects.clear()
    var attention: Attention
    if showing_world and (island or app.monitors.mode == app.monitors.Mode.USE):
        _window_rects = app.monitors.island_window_rects()
        if _window_rects:
            attention = Attention.new(world.camera, app.get_viewport().get_visible_rect(), _window_rects)
            attention.visible = not app.get_viewport().disable_3d
            attention.reduced_motion = Config.preferred(db.settings, "preferences.display", "reduced_motion", false)
            attention.outdoors = db.outdoors(db.area)
            attention.raining = attention.outdoors and world.weather.mode == "Rain"
    _door.refresh(app,island and not app.carry.dragging)
    var now := Time.get_ticks_msec()
    var step := minf(dt,.066)
    for identity: String in workers.keys():
        var work: Runner = workers[identity]
        if work.snooze_until and now>=work.snooze_until: _aside(work,false)
        if not work.aside and work.reported_until and now>=work.reported_until:
            if work.follow_player:
                work.reported_until = 0
                work.receipt = {}
                work.confirmation = {}
                work.push("ready")
                app_revision += 1
            else: _dismiss(work)
        if work.dismissed and (not work.name or (work.is_helper() and not island)):
            _release(identity)
            continue
        if work.token and not work.is_helper():
            work.review(foreground==work.token and work.selected and not _opening.has(work.token),dt)
        # A balloon signal lands when Work Focus hides the island.
        if not animate and not work.passage:
            if work.name: work.land_balloon(world.visitors[work.name].actor)
            continue
        if animate and not work.token and work.live=="question":
            work.quiet_until = jobs.turns.get(work.project,{}).get("quiet_until",0)
        if work.dismissed or (work.reviewed and not work.aside and not work.follow_player):
            if not island and not work.passage: continue
            work.departure_delay += step
            if work.dismissed or work.departure_delay>=.38:
                _depart(identity,work,step)
            else:
                _arrive(work,step)
            continue
        if not animate:
            _arrive(work,step)
            continue
        # A question can bring a new visitor into view beside an app.
        # Other arrivals still wait for the player to return to the island.
        var calling: bool = attention and not app.get_viewport().disable_3d and work.wants_attention()
        if not (island or calling) and (not work.name or work.area!=db.area): continue
        if not work.name: _appoint(work)
        var guest: Dictionary = world.visitors[work.name]
        if _place(work,guest,dt,island and not app.carry.dragging):
            _arrive(work,step)
            if work.passage and not work.selectable():
                guest.target = Vector2(guest.actor.position.x,guest.actor.position.z)
                continue
            if work.live=="failed":
                work.props.clear(world)
                guest.actor.set_assignment("")
                continue
            var page := _browser_page(work)
            if work.set_browsing(page!=null) and work.token: app_revision += 1
            # Rotate opening acts across requests, never across animation loops.
            var fresh := calling and not work.window_attention
            if fresh: work.ground_turn = _ground_turn
            work.tick(world,guest,step,attention)
            if fresh and work.attention_routine in Attention.GROUND:
                _ground_turn = (Attention.GROUND.find(work.attention_routine) + 1) % Attention.GROUND.size()
            var can_review: bool = work.seeking and work.token!="" and _can_open(work)
            work.props.update(app,work,guest,step,page,can_review)
    if animate: _routes(workers.keys())

func _title(work: Runner) -> String:
    if work.session: return work.source
    return work.source+"   ·   "+db.projects.get(work.project,{}).get("name","Personal")

func _chat_title(work: Runner) -> String:
    if work.token: return work.chat_title
    return db.projects.get(work.project,{}).get("chats",{}).get(work.chat,{}).get("name","")

func _face(actor) -> Rect2:
    var head: Vector3 = actor.head_center()
    var camera: Camera3D = world.camera
    if camera.is_position_behind(head): return Rect2()
    var center := camera.unproject_position(head)
    var width := .48 if actor.kind=="axolotl" else .342
    var radius := center.distance_to(camera.unproject_position(head+camera.global_basis.x*width))
    var extent := Vector2(radius,radius*.9)
    var face := Rect2(center-extent,extent*2.)
    if actor.kind in ["rabbit", "fox"]:
        var top: Vector2 = camera.unproject_position(actor.caption_anchor()-Vector3.UP*.12)
        face = face.expand(top)
    return face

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
        var field = visitor.actor._field
        if field and field.umbrella and field.umbrella.is_visible_in_tree():
            _occupied.append(field.umbrella.bounds(world.camera))
        if field and field.knock and field.knock.is_visible_in_tree():
            _occupied.append(field.knock.bounds(world.camera))
        if field and field.balloons and field.balloons.is_visible_in_tree():
            _occupied.append(Attention.Balloons.sweep_bounds(world.camera, visitor.actor.global_position + visitor.actor.attention_offset))
        if field and field.fairy and field.fairy.is_visible_in_tree():
            _occupied.append(Attention.Fairy.sweep_bounds(world.camera, visitor.actor.global_position, field.fairy.hand))
    if app.ui.task_bar.visible: _occupied.append(app.ui.task_bar.get_rect())
    if _door.notice and _door.notice.visible: _occupied.append(_door.notice.get_rect())
    _occupied.append_array(_window_rects)
    var target: String = app.interaction_target()
    var list := by_visitor.values()
    if list.size()>1: list.sort_custom(func(a,b):return int(a.seeking)>int(b.seeking))
    for worker: Runner in list:
        var id := "@"+worker.name
        var guest: Dictionary = world.visitors[worker.name]
        if not guest.actor.visible or not guest.passing.selectable() or not worker.selectable() or worker.live=="stopping":
            worker.badge.hide()
            continue
        if _window_rects.any(func(rect: Rect2): return rect.intersects(heads[worker.name])):
            worker.badge.hide()
            continue
        worker.badge.refresh(worker,_title(worker),_chat_title(worker),target==id,_can_open(worker))
        var anchor: Vector2 = world.screen_anchor(id)
        worker.badge.project(anchor,heads[worker.name],_occupied,app.ui.screen.size,world.clock)
        worker.badge.offer(worker,guest.actor,world.camera,app.ui.screen.size,_accept)

func _accept(name_: String, job: int, request: String, positive: bool) -> void:
    var work: Runner = by_visitor.get(name_)
    if not work or work.job!=job or not work.seeking or not work.wants_attention(): return
    if app.busy or app.mode or app.monitors.is_focused() or app.carry.dragging: return
    var guest: Dictionary = world.visitors[name_]
    if not guest.actor.visible or not guest.passing.selectable() or not work._reached: return
    var at := Vector2(guest.actor.position.x,guest.actor.position.z)
    if db.player.distance_to(at)>1.97 or not guest.passing._same_side(world,db.player,at): return
    if work.confirmation.get("native",false):
        if work.confirmation.get("request")!=request: return
        if not app.feeds.answer_agent_permission(work.token,work.session,request,positive):
            app.toast("Open the conversation to review the current permission.","help")
            return
    elif work.token:
        if work.receipt.get("state")!="pending" or work.receipt.request!=request or work.confirmation.get("request")!=request: return
        if Time.get_ticks_msec()>=work.reported_until: return
        var client: Dictionary = app.monitors.workspace.find_window(work.token)
        if not client or not Apps.running(client): return
        work.receipt.state = "accepted" if positive else "declined"
        _report(client,"think",work.session,true)
    else:
        var current := Activity.confirmation(jobs.turns.get(work.project,{}))
        if current.is_empty() or current.request!=request or work.confirmation!=current: return
        var problem: String = jobs.answer_turn(work.project,job,request,{current.id:current.label if positive else current.negative})
        if problem:
            app.toast(problem,"help")
            return
    guest.actor._field.kit.clicked(positive)
    app.sound.cue("switch")

func _talk(name_: String) -> void:
    if by_visitor.has(name_) and not app.mode and not app.busy:
        app.use_world("@"+name_)

func options(name_: String, at: Vector2) -> bool:
    var work: Runner = by_visitor.get(name_)
    if not work or not work.selectable() or app.mode or app.busy or app.monitors.is_focused(): return false
    app.open("worker_menu",{"visitor":name_,"job":work.job,"at":at})
    return true

func _menu(params: Dictionary) -> void:
    var work: Runner = by_visitor.get(params.visitor)
    if not work or params.job!=work.job:
        app.back()
        return
    var ui = app.ui
    ui.dim(.13)
    var card := U.sheet(ui.overlay,U.PAPER,U.R_CARD,U.MD,U.MD)
    card.name = "AgentMenu"
    U.min_width(card,U.LIMIT)
    var box := U.col(card,U.SNUG)
    var row := U.row(box,U.GAP)
    U.glyph(row,"agent",U.ICON_XL,Tag.accent_for(work))
    var details := U.stretch(U.col(row,U.TIGHT))
    U.trim(U.txt(details,work.source,U.BODY,U.INK,U.HEAVY))
    var identity := Appearance.details(work)
    if identity: U.trim(U.txt(details,identity,U.CAPTION,U.PINE))
    U.trim(U.txt(details,Activity.label(work.status())+"   ·   "+db.projects.get(work.project,{}).get("name","Personal"),U.CAPTION,U.SOFT))
    if work.parent_session:
        var parent: Runner = workers.get(_app_key(work.token,work.parent_session))
        U.trim(U.txt(details,"Helping "+(parent.source if parent else "#"+work.parent_session),U.CAPTION,U.PINE))
    U.round_btn(row,"close","Close",app.back,U.DENSE)
    var choices := [["Archive","Archive","folder","Dismiss this visit. The task and chat stay open."]]
    if work.live!="failed":
        choices.push_front(["Snooze","Snooze for 10 minutes","moon","Wait to the side and resume automatically."])
        choices.push_front(["Resume","Resume","play","Return to the task on the island."] if work.aside else
            ["Settle","Settle","pin","Walk to the side and wait there until called."])
        choices.push_front(["StopFollowing","Stop following","close","Return to their usual activity."] if work.follow_player else
            ["Follow","Follow me","person","Walk with you and wait at closed rooms."])
    if _can_open(work):
        choices.push_front(["Open","Open parent conversation","launch","Return to the parent agent’s conversation."]
            if work.is_helper() else ["Open","Open conversation","launch","Return to this agent’s window."])
    choices.insert(1,["AssignCharacter","Assign character…","shirt","Edit which characters arrive for this agent app and model."])
    for item: Array in choices:
        var main: bool = item[0]=="Open"
        var button := U.button(box,item[1],_choose.bind(params,item[0]),U.PINE if main else U.WHITE,
            U.WHITE if main else U.INK,item[2],U.TOOL)
        button.name = "Agent"+item[0]
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.tooltip_text = item[3]
    U.txt(box,"Archiving keeps the conversation open.",U.MICRO,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER)
    card.reset_size()
    var padding := Vector2.ONE * U.px(U.MD)
    var corner: Vector2 = params.at+padding
    if corner.x+card.size.x>ui.screen.size.x: corner.x = params.at.x-card.size.x-padding.x
    card.position = corner.clamp(padding,ui.screen.size-card.size-padding).round()

func _choose(params: Dictionary, action: String) -> void:
    var work: Runner = by_visitor.get(params.visitor)
    app.close_all()
    if not work or work.job!=params.job or work.dismissed: return
    if work.live=="failed" and action not in ["Open","Archive","AssignCharacter"]: return
    match action:
        "Open": _talk(work.name)
        "AssignCharacter": app.open("settings",{"category":"agents","agent_target":CharacterRules.target(work)})
        "Follow": _follow(work,true)
        "StopFollowing": _follow(work,false)
        "Settle": _aside(work,true)
        "Resume": _aside(work,false)
        "Snooze": _aside(work,true,Time.get_ticks_msec()+600000)
        "Archive":
            if not work.token or work.live not in ["done","failed"]: _archived[work.identity] = work.job
            _dismiss(work)

func _has_chat(work: Runner) -> bool:
    return db.projects.get(work.project,{}).get("chats",{}).has(work.chat)

func _can_open(work: Runner) -> bool:
    if not work.is_helper(): return true
    if not work.token: return _has_chat(work)
    if not app.feeds.nested or not work.parent_session or work.parent_session==work.session: return false
    if work.agent_kind in ["t3","opencode"]: return true
    var parent: Runner = workers.get(_app_key(work.token,work.parent_session))
    return work.agent_kind=="codex" and parent!=null and parent.selected

func _open_parent(work: Runner) -> void:
    if not _can_open(work): return
    if not work.token:
        if work.aside: _aside(work,false)
        app.modules.prompt.monitor.view_chat(work.project,work.chat)
        return
    if not app.feeds.select_agent(work.token,work.parent_session):
        app.toast("Parent conversation unavailable.","agent")
        return
    var request := {"worker":work,"session":work.parent_session}
    _parent_open = request
    get_tree().create_timer(3.).timeout.connect(func():
        if not is_same(_parent_open,request): return
        _parent_open = {}
        if not app.mode and not app.busy and not app.monitors.is_focused():
            app.toast("Parent conversation unavailable.","agent"))

func _show_parent(request: Dictionary) -> void:
    if not is_same(_parent_open,request): return
    _parent_open = {}
    if app.mode or app.busy or app.monitors.is_focused(): return
    var work: Runner = request.worker
    if work.parent_session!=request.session: return
    if app.monitors.workspace.attach(work.token,-1,true) and by_visitor.get(work.name)==work and not work.dismissed and work.aside:
        _aside(work,false)

func open(name_: String) -> bool:
    var worker: Runner = by_visitor.get(name_)
    if not worker: return false
    _parent_open = {}
    if worker.dismissed: return true
    if worker.is_helper():
        _open_parent(worker)
        return true
    if worker.token:
        if not app.feeds.nested:
            for id in app.feeds.clients:
                if app.feeds.info(id).get("token")==worker.token:
                    app.monitors.focus_screen(id)
                    if worker.aside: _aside(worker,false)
                    return true
            _dismiss(worker)
            return true
        var space = app.monitors.workspace
        var info: Dictionary = space.find_window(worker.token)
        if not info or not info.kind in Apps.AGENTS:
            app.toast("That agent window has closed.","agent")
            _dismiss(worker)
            return true
        if space.attach(worker.token,-1,true):
            if worker.session:
                _opening[worker.token] = worker.session
                if not app.feeds.select_agent(worker.token,worker.session) and not worker.selected:
                    app.toast("Select this conversation in "+Apps.name_of(info)+".","agent")
            if worker.aside: _aside(worker,false)
    elif _has_chat(worker):
        if worker.aside: _aside(worker,false)
        app.modules.prompt.monitor.view_chat(worker.project,worker.chat)
    else: app.open("codex_tasks")
    return true

# A web search is not a screen share. Only accept an exact, attached browser
# on the worker's own computer. No fallback to the player's focused window.
func browser_for(computer: String, id: String) -> String:
    if not app.feeds.nested or id.length()!=24 or not id.is_valid_hex_number(false): return ""
    var space = app.monitors.workspace
    for slot: int in space.ids(computer,false):
        var window: Dictionary = app.feeds.info(slot)
        if window.kind in ["firefox","chrome"] and str(window.token).sha256_text().left(24)==id:
            return window.token
    return ""

func _linked_slot(work: Runner) -> int:
    var slot: int = app.monitors.workspace.slot_for(work.browser_token)
    if slot<0: return -1
    var client: Dictionary = app.feeds.info(slot)
    if client.get("token")!=work.browser_token or client.get("computer")!=work.computer: return -1
    if client.get("kind") not in ["firefox","chrome"] or not Apps.running(client): return -1
    if client.get("suspended",false) or client.get("minimized",false): return -1
    return slot

func _browser_page(work: Runner) -> Texture2D:
    if not app.feeds.nested or work.aside or work.live=="question" or work.live in Runner.FINISHED: return null
    if work.browser_token:
        var slot := _linked_slot(work)
        if slot<0 or app.feeds.info(slot).state!="live": return null
        return app.feeds.texture(slot)
    # An embedded preview has no monitor. The agent's window itself contains
    # private messages and must never be used as the source.
    if work.agent_kind=="t3": return app.feeds.agent_preview(work.token,work.session)
    return null

# Window-scoped MCP reports carry no session ID. Never guess which of two
# parallel jobs sent one, even if the player is looking at one of them.
func _report_target(token: String) -> Variant:
    var candidates := []
    var active := []
    for work: Runner in workers.values():
        if work.token!=token or work.dismissed: continue
        candidates.append(work.session)
        if work.live!="ready" and work.live not in Runner.FINISHED: active.append(work.session)
    if active.size()==1: return active[0]
    if candidates.size()>1: return null
    return candidates[0] if candidates else ""

# A receipt belongs to one visitor. Poll by receipt even when another tab
# has since started work. Only a click on the island can supply an answer.
func confirm(info: Dictionary, prompt: String, request: String) -> Dictionary:
    if request:
        for candidate: Runner in workers.values():
            if candidate.token==info.token and not candidate.dismissed and candidate.receipt.get("request")==request \
                and Time.get_ticks_msec()<candidate.reported_until:
                return candidate.receipt.duplicate()
        return {"error":"That request is no longer available."}
    var session = _report_target(info.token)
    if session==null: return {"error":"Several conversations are working in this window."}
    var identity := _app_key(info.token,session)
    var work: Runner = workers.get(identity)
    if work and work.live=="question":
        return {"error":"A question is already waiting for this window."}
    if _archived.has(identity):
        return {"error":"This agent is archived on the island."}
    if not external(info,"question",true): return {"error":"Choose a running agent."}
    work = workers[identity]
    var id := Crypto.new().generate_random_bytes(16).hex_encode()
    work.confirmation = {"request":id,"label":"Accept","negative":"Decline","prompt":prompt}
    work.receipt = {"request":id,"state":"pending"}
    return work.receipt.duplicate()

func _agent_source(token: String) -> Dictionary:
    for source: Dictionary in app.plugins.call_hook(&"agent_source", [token]):
        if source: return source
    return {}

func external(info: Dictionary, action: String, reported := false, browser := "", source := "") -> bool:
    var session = _report_target(info.get("token",""))
    if session==null: return false
    return _report(info,action,session,reported,browser,source)

func _report(info: Dictionary, action: String, session: String, reported := false, browser := "", source := "") -> bool:
    if not info.get("token","") or info.get("kind","") not in Apps.AGENTS or not Apps.running(info): return false
    var identity := _app_key(info.token,session)
    var work: Runner = workers.get(identity)
    var token := browser_for(info.computer,browser) if browser else ""
    if browser and (action!="web" or not token): return false
    var item := _agent_source(source) if source else {}
    if source and (action not in ["read","search"] or not item): return false
    if work and work.receipt.get("state")=="pending":
        if action!="failed" and (not reported or action=="question"): return true
        work.receipt = {}
        work.confirmation = {}
    if _archived.has(identity):
        if action in ["done","failed","idle"]: _archived.erase(identity)
        return true
    if action=="idle":
        if not work: return true
        if not session and work.live in Runner.FINISHED: return true
        if work.follow_player and (session or reported or info.kind!="codex"):
            if work.live in Runner.FINISHED: return true
            action = "ready"
        elif session or reported or info.kind!="codex":
            _dismiss(work)
            return true
        else:
            # Codex CLI exposes only working/ready. A return to ready after
            # observed work is a result to review, never a fresh job on launch.
            action = "done"
    if not Activity.LABELS.has(action): return false
    if not work:
        work = _allocate(identity)
        var profile: Dictionary = Apps.AGENTS[info.kind]
        work.session = session
        work.agent_kind = info.kind
        work.harness = info.kind
        work.model = profile.model
        work.tint = profile.tint
        work.outfit = posmod(int(info.get("instance",0))+maxi(0,int(session)-1),4)
    # Reports have no permanent connection. A crashed or disconnected
    # reporter must not leave a worker waiting forever. Native jobs use
    # their own lifetime and do not expire during long tasks.
    work.reported_until = Time.get_ticks_msec()+90000 if reported and action not in ["done","failed"] else 0
    if work.live!=action:
        work.quiet_until = 0
        app_revision += 1
    work.token = info.token
    work.computer = info.computer
    if token or action!="web" or reported: work.browser_token = token
    if action!="question": work.confirmation = {}
    if not session:
        work.source = Apps.name_of(info)
        work.selected = true
    if app.feeds.nested:
        var s = app.monitors.workspace.sessions
        work.project = s.corner(info.computer)
        work.owner = s.desk_id(info.computer)
    elif not work.project:
        work.project = db.active
    work.push(action,false,"",item.get("id",""))
    if not _seen.has(info.token): _seen[info.token] = {}
    return true

# The dock has one button per window. Give outstanding questions priority
# here only. The world never folds sibling jobs into this summary.
func _representative(token: String) -> Runner:
    var best: Runner
    var rank := -1
    for work: Runner in workers.values():
        if work.token!=token or work.dismissed: continue
        var score := 2
        if work.live=="question" and not work.aside: score = 5
        elif work.action=="browse": score = 4
        elif work.live=="ready" or work.aside: score = 0
        elif work.live in Runner.FINISHED: score = 1
        elif work.selected: score = 3
        if score>rank:
            best = work
            rank = score
    return best

func reported_activity(token: String) -> String:
    var work := _representative(token)
    return work.status() if work else ""

func needs_attention(token: String) -> bool:
    var work := _representative(token)
    return work!=null and not work.aside and work.live=="question"

func _marker(client: Dictionary, seen: Dictionary, session: String, marker: Dictionary, helper := false) -> void:
    var serial := int(marker.get("serial",0))
    var previous: int = seen.get(session,0)
    var current: String = marker.get("activity","idle")
    # Parent metadata can arrive without an activity change.
    if helper and serial>=previous and not Activity.helper_visible(current):
        seen[session] = serial
        _forget(client.token,session)
        return
    if serial<=previous: return
    seen[session] = serial
    # Keep a fast tool visible without replaying a finished turn or a
    # question that was already answered between two compositor polls.
    var recent: Array = marker.get("recent",[])
    if current not in ["ready","question","idle","failed","done"] and serial>previous+1:
        var first := maxi(0,recent.size()-(serial-previous))
        for i in range(recent.size()-2,first-1,-1):
            if recent[i] in ["done","idle","failed","question"]: break
            if recent[i] in ["search","edit","command","read","web","tool"]:
                _report(client,recent[i],session)
                break
    _report(client,current,session)

func _forget(token: String, session: String) -> void:
    var identity := _app_key(token,session)
    _archived.erase(identity)
    var work: Runner = workers.get(identity)
    if work and not work.dismissed: _dismiss(work)

func _sessions(client: Dictionary, records: Array) -> void:
    var token: String = client.token
    var seen: Dictionary = _seen[token]
    var present := {}
    var selected := ""
    for record: Dictionary in records:
        var session: String = record.id
        present[session] = true
        if record.get("selected",false): selected = session
    if _opening.has(token) and (_opening[token]==selected or not present.has(_opening[token]) or _foreground()!=token):
        _opening.erase(token)
    # A first native snapshot may follow an early explicit report from
    # the same app. Adopt that visitor when ownership is unambiguous.
    var legacy := _app_key(token,"")
    if workers.has(legacy) and not workers[legacy].dismissed and records:
        var first := _app_key(token,records[0].id)
        if records.size()==1 and not workers.has(first):
            var early: Runner = workers[legacy]
            workers.erase(legacy)
            workers[first] = early
            early.identity = first
            early.session = records[0].id
        else:
            _dismiss(workers[legacy])
    for session: String in seen.keys():
        if not present.has(session):
            _forget(token,session)
            seen.erase(session)
    for record: Dictionary in records:
        var session: String = record.id
        var parent: String = record.get("parent","")
        var inline: bool = record.get("inline",false)
        var helper: bool = record.get("subagent",false) or inline or not parent.is_empty()
        _marker(client,seen,session,record,helper)
        var work: Runner = workers.get(_app_key(token,session))
        if not work: continue
        var was_helper := work.is_helper()
        work.subagent = helper
        work.parent_session = parent
        _identify(work,record,client.kind,was_helper!=work.is_helper())
        work.chat_title = record.get("title","")
        work.inline_child = inline
        work.selected = selected==session or (work.inline_child and selected!="" and selected==work.parent_session)
        var tab := int(record.get("tab",0))
        var label := "Subagent "+session if helper else ("Tab "+str(tab) if tab>0 else "#"+session)
        work.source = Apps.name_of(client)+" · "+label
        if client.kind!="opencode" or work.dismissed or work.receipt.get("state")=="pending": continue
        var permission: Dictionary = record.get("permission",{})
        if not permission.is_empty() and work.live=="question":
            work.confirmation = {"native":true,"request":permission.request,"prompt":permission.prompt,
                "label":"Allow once","negative":"Reject pending permissions in this conversation"}
        elif work.confirmation.get("native",false):
            work.confirmation = {}
    # Foreground the window only after its adapter reports the exact parent.
    if _parent_open and _parent_open.worker.token==token and _parent_open.session==selected:
        _show_parent.call_deferred(_parent_open)

func _native_events(monitors: Array, detached: Array) -> void:
    # A browser can exit independently of a long-lived agent. Fold away
    # the panel instead of leaving an unrelated search animation behind.
    for runner: Runner in workers.values():
        if not runner.browser_token or _linked_slot(runner)>=0: continue
        runner.props.hide_page()
        runner.browser_token = ""
        if runner.live=="web": runner.push("think")
    var live := {}
    for client: Dictionary in monitors+detached:
        if client.get("kind") not in Apps.AGENTS or not Apps.running(client): continue
        var token: String = client.token
        live[token] = true
        var marker = client.get("agent_activity")
        if not marker is Dictionary:
            # A busy observer can miss a snapshot. Don't forget the job
            # or keep counting review time on a stale selection.
            for work: Runner in workers.values():
                if work.token==token and work.session: work.selected = false
            continue
        if not _seen.has(token): _seen[token] = {}
        if marker.has("workers"): _sessions(client,marker.workers)
        else:
            _marker(client,_seen[token],"",marker)
            var work: Runner = workers.get(_app_key(token,""))
            if work: _identify(work,marker,client.kind)
    for token: String in _seen.keys():
        if live.has(token): continue
        for session: String in _seen[token]: _forget(token,session)
        _forget(token,"")
        _opening.erase(token)
        _seen.erase(token)
