extends Node
## Bind a character to one specific live conversation or managed app token.
## Only structured activity can create one. Never infer work from an open
## terminal, the active corner, time elapsed or a window title.
const Runner = preload("res://world/worker_walk.gd")
const Door = preload("res://world/visitor_door.gd")
const Activity = preload("res://core/worker_activity.gd")
const Tag = preload("res://ui/worker_tag.gd")
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const Sources = preload("res://meeting/sources.gd")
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
var _archived := {}
var _labels: Control
var _occupied := []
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
            work.push("done" if outcome.state=="Done" else "failed",Activity.asks_for_reply(outcome))
            if outcome.state=="Stopped": work.reviewed = true
            return
        work.reviewed = true
        return
    if not work: work = _allocate(identity)
    if work.job!=turn.id:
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
    var action := Activity.display(turn)
    var step: Dictionary = turn.steps.back() if turn.get("steps",[]) else {}
    var file: String = step.get("file","") if action=="read" else ""
    var source := Sources.resolve(app,step.source) if action=="read" and step.has("source") else {}
    var item: String = source.get("id","")
    work.browser_token = browser_for(work.computer,step.browser) if action=="web" and step.has("browser") else ""
    work.confirmation = Activity.confirmation(turn)
    work.push(action,false,file,item)

func _appoint(work: Runner) -> void:
    var primary := not work.token and not by_visitor.has("otter")
    if primary:
        work.name = "otter"
    else:
        _next += 1
        work.name = "courier"+str(_next)
        # A second copy of the same app keeps its fur and emblem. Prefer
        # the window's own trim even if it reports before the first window.
        var free := [0,1,2,3] if work.token else [1,2,3]
        for w: Runner in by_visitor.values():
            if w.model==work.model: free.erase(w.outfit)
        if free and not work.outfit in free: work.outfit = free.front()
        if not work.token: work.tint = work.outfit
        var helper: Dictionary = world.add_visitor(work.name,work.model,db.player,work.outfit)
        helper.actor.visible = false
    by_visitor[work.name] = work
    work.badge = Tag.new()
    work.badge.setup(_labels,work.name,_talk)
    work.badge.context_requested.connect(options)
    var guest: Dictionary = world.visitors[work.name]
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
        if work.name: _park(work,world.visitors[work.name])
        var following: bool = work.wants_attention() or work.work_area!=db.area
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
    if work.entry!=Runner.Entry.LOCAL and work.live=="question" and not work.aside:
        _park(work,guest)
        if island and work.entry!=Runner.Entry.LATER and work.wants_attention():
            _door.visit(app,work,guest,minf(dt,.066))
        return false
    if work.work_area and work.work_area!=db.area and not work.wants_attention():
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
    if not work.work_area:
        work.work_area = db.area
        work.home = Vector2(guest.actor.position.x,guest.actor.position.z)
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
        return

func _foreground() -> String:
    if not app.feeds.nested or app.mode or app.busy: return ""
    var slot: int = app.feeds.active
    if slot<0 or app.monitors.selected!=slot or app.monitors.mode!=app.monitors.Mode.USE: return ""
    var space = app.monitors.workspace
    if space.palette.visible or space.hidden(slot) or not app.feeds.texture(slot): return ""
    if not app.get_window().has_focus() and not app.force_input: return ""
    return app.feeds.info(slot).get("token","")

func _dismiss(work: Runner) -> void:
    if work.token: app_revision += 1
    work.props.hide_page()
    work.reported_until = 0
    work.dismissed = true
    work.seeking = false
    work.confirmation = {}
    work.reset_route()

func _aside(work: Runner, enabled: bool, until := 0) -> void:
    work.set_aside(world,enabled,until)
    if work.token: app_revision += 1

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
    if not workers: return
    var foreground := _foreground()
    var island: bool = animate and not app.mode and not app.busy and not app.monitors.is_focused() \
        and (app.force_input or app.get_window().mode!=Window.MODE_MINIMIZED) \
        and not world.flight.active and not (app.feeds.nested and app.monitors.workspace.palette.visible)
    _door.refresh(app,island and not app.carry.dragging)
    var now := Time.get_ticks_msec()
    var step := minf(dt,.066)
    for identity: String in workers.keys():
        var work: Runner = workers[identity]
        if work.snooze_until and now>=work.snooze_until: _aside(work,false)
        if not work.aside and work.reported_until and now>=work.reported_until: _dismiss(work)
        if work.dismissed and not work.name:
            _release(identity)
            continue
        if work.token: work.review(foreground==work.token,dt)
        # Keep observing every job while the desktop covers the island.
        # Do not spend either end of the animation behind an opaque window.
        if not animate: continue
        if work.dismissed or (work.reviewed and not work.aside):
            if not island: continue
            work.departure_delay += step
            if work.dismissed or work.departure_delay>=.38:
                _depart(identity,work,step)
            continue
        # Visitors already in the world can keep working and answering
        # requests behind a panel. Only transitions need an audience.
        if not island and (not work.name or work.passage or work.area!=db.area): continue
        if not work.name: _appoint(work)
        if not work.token and work.live=="question":
            work.quiet_until = jobs.turns.get(work.project,{}).get("quiet_until",0)
        var guest: Dictionary = world.visitors[work.name]
        if _place(work,guest,dt,island and not app.carry.dragging):
            if work.passage:
                if work.passage.advance(step,false):
                    work.passage.clear()
                    work.passage = null
                elif not work.selectable():
                    guest.target = Vector2(guest.actor.position.x,guest.actor.position.z)
                    continue
            var page := _browser_page(work)
            if work.set_browsing(page!=null) and work.token: app_revision += 1
            work.tick(world,guest,step)
            work.props.update(app,work,guest,step,page)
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
    var face := Rect2(center-extent,extent*2.)
    if actor.kind in ["rabbit", "fox"]:
        var top: Vector2 = camera.unproject_position(actor.global_position+Vector3.UP*actor.pick_height())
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
    if app.ui.task_bar.visible: _occupied.append(app.ui.task_bar.get_rect())
    if app.ui.legend.visible: _occupied.append(app.ui.legend.get_rect())
    if _door.notice and _door.notice.visible: _occupied.append(_door.notice.get_rect())
    var target: String = app.interaction_target()
    var list := by_visitor.values()
    if list.size()>1: list.sort_custom(func(a,b):return int(a.seeking)>int(b.seeking))
    for worker: Runner in list:
        var id := "@"+worker.name
        var guest: Dictionary = world.visitors[worker.name]
        if not guest.actor.visible or not guest.passing.selectable() or not worker.selectable() or worker.live=="stopping":
            worker.badge.hide()
            continue
        worker.badge.refresh(worker,_title(worker),target==id)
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
    if work.token:
        if work.receipt.get("state")!="pending" or work.receipt.request!=request or work.confirmation.get("request")!=request: return
        if Time.get_ticks_msec()>=work.reported_until: return
        var client: Dictionary = app.monitors.workspace.find_window(work.token)
        if not client or not Apps.running(client): return
        work.receipt.state = "accepted" if positive else "declined"
        external(client,"think",true)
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
    var card := U.sheet(ui.overlay,U.PAPER,22,14,14,7)
    card.name = "AgentMenu"
    card.custom_minimum_size.x = 332
    var box := U.col(card,6)
    var row := U.row(box,10)
    U.glyph(row,"agent",32,Tag.COLORS[work.tint])
    var details := U.stretch(U.col(row,-2))
    U.trim(U.txt(details,work.source,18,U.INK,920))
    U.trim(U.txt(details,Activity.label(work.status())+"   ·   "+db.projects.get(work.project,{}).get("name","Personal"),14,U.SOFT))
    U.round_btn(row,"close","Close",app.back,32)
    var choices := [
        ["Open","Open conversation","launch","Return to this agent’s window."],
        ["Settle","Settle","pin","Walk to the side and wait there until called."],
        ["Snooze","Snooze for 10 minutes","moon","Wait to the side and resume automatically."],
        ["Archive","Archive","folder","Dismiss this visit. The task and chat stay open."]]
    if work.aside: choices[1] = ["Resume","Resume","play","Return to the task on the island."]
    for item: Array in choices:
        var main: bool = item[0]=="Open"
        var button := U.button(box,item[1],_choose.bind(params,item[0]),U.PINE if main else U.WHITE,
            U.WHITE if main else U.INK,item[2],41,12,13,16)
        button.name = "Agent"+item[0]
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.tooltip_text = item[3]
    U.txt(box,"Archiving keeps the conversation open.",13,U.SOFT,720,HORIZONTAL_ALIGNMENT_CENTER)
    card.reset_size()
    var padding := Vector2(12,12)
    var corner: Vector2 = params.at+padding
    if corner.x+card.size.x>ui.screen.size.x: corner.x = params.at.x-card.size.x-padding.x
    card.position = corner.clamp(padding,ui.screen.size-card.size-padding).round()

func _choose(params: Dictionary, action: String) -> void:
    var work: Runner = by_visitor.get(params.visitor)
    app.close_all()
    if not work or work.job!=params.job or work.dismissed: return
    match action:
        "Open": _talk(work.name)
        "Settle": _aside(work,true)
        "Resume": _aside(work,false)
        "Snooze": _aside(work,true,Time.get_ticks_msec()+600000)
        "Archive":
            var identity := "app:"+work.token if work.token else "pip:"+work.project
            if work.live not in ["done","failed"]: _archived[identity] = work.job
            _dismiss(work)

func open(name_: String) -> bool:
    var worker: Runner = by_visitor.get(name_)
    if not worker: return false
    if worker.dismissed: return true
    if worker.token:
        var space = app.monitors.workspace
        var info: Dictionary = space.find_window(worker.token)
        if not info or not info.kind in Apps.AGENTS:
            app.toast("That agent window has closed.","agent")
            _dismiss(worker)
            return true
        if space.attach(worker.token,-1,true):
            if worker.aside: _aside(worker,false)
            if worker.live=="question": worker.quiet_until = Time.get_ticks_msec()+60000
    elif db.projects.get(worker.project,{}).get("chats",{}).has(worker.chat):
        if worker.aside: _aside(worker,false)
        app.modules.studio.prompt.monitor.view_chat(worker.project,worker.chat)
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
    if work.agent_kind=="t3": return app.feeds.agent_preview(work.token)
    return null

# A receipt belongs to a single live window. The caller can ask or poll.
# Only a click on the island can supply the answer. It grants no permissions.
func confirm(info: Dictionary, prompt: String, request: String) -> Dictionary:
    var work: Runner = workers.get("app:"+info.token)
    if request:
        if not work or work.receipt.get("request")!=request or Time.get_ticks_msec()>=work.reported_until:
            return {"error":"That request is no longer available."}
        return work.receipt.duplicate()
    if work and work.live=="question":
        return {"error":"A question is already waiting for this window."}
    if _archived.has("app:"+info.token):
        return {"error":"This agent is archived on the island."}
    if not external(info,"question",true): return {"error":"Choose a running agent."}
    work = workers["app:"+info.token]
    var id := Crypto.new().generate_random_bytes(16).hex_encode()
    work.confirmation = {"request":id,"label":"Accept","negative":"Decline","prompt":prompt}
    work.receipt = {"request":id,"state":"pending"}
    return work.receipt.duplicate()

func external(info: Dictionary, action: String, reported := false, browser := "", source := "") -> bool:
    if not app.feeds.nested or not info.get("token","") or info.get("kind","") not in Apps.AGENTS or not Apps.running(info): return false
    var identity: String = "app:"+info.token
    var work: Runner = workers.get(identity)
    var token := browser_for(info.computer,browser) if browser else ""
    if browser and (action!="web" or not token): return false
    var item := Sources.resolve(app,source) if source else {}
    if source and (action not in ["read","search"] or not item): return false
    if work and work.receipt.get("state")=="pending":
        if not reported: return true
        if action=="question": return true
        work.receipt = {}
        work.confirmation = {}
    if _archived.has(identity):
        if action in ["done","failed","idle"]: _archived.erase(identity)
        return true
    if action=="idle":
        if not work: return true
        if work.live in Runner.FINISHED: return true
        if reported or info.kind!="codex":
            _dismiss(work)
            return true
        # Codex CLI exposes only working/ready. A return to ready after
        # observed work is a result to review, never a fresh job on launch.
        action = "done"
    if not Activity.LABELS.has(action): return false
    if not work:
        work = _allocate(identity)
        var profile: Dictionary = Apps.AGENTS[info.kind]
        work.agent_kind = info.kind
        work.model = profile.model
        work.tint = profile.tint
        work.outfit = posmod(int(info.get("instance",0)),4)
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
    work.source = Apps.name_of(info)
    var s = app.monitors.workspace.sessions
    work.project = s.corner(info.computer)
    work.owner = s.desk_id(info.computer)
    work.push(action,false,"",item.get("id",""))
    _seen[info.token] = _seen.get(info.token,-1)
    return true

func reported_activity(token: String) -> String:
    var work: Runner = workers.get("app:"+token)
    return work.status() if work and not work.dismissed else ""

func needs_attention(token: String) -> bool:
    var work: Runner = workers.get("app:"+token)
    return work!=null and not work.dismissed and not work.aside and work.live=="question"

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
        _archived.erase("app:"+token)
        if workers.has("app:"+token): _dismiss(workers["app:"+token])
