extends RefCounted
## The exterior and interior are different coordinate systems. Keep the
## traveller parked in the old one until the player admits this visitor.
const Notice = preload("res://ui/door_notice.gd")
const Runner = preload("res://world/worker_walk.gd")
const Courtesy = preload("res://world/courtesy.gd")
const CROSS_TIME := .46
var notice: Notice
var _visitor: Runner
var _job := 0
var _room := ""
var _delay := .0
var _landing := Vector2.INF
var _progress := .0
var _asked_for_space := false

func clear() -> void:
    if notice:
        notice.hide()
        notice.queue_free()
        notice = null
    _visitor = null
    _landing = Vector2.INF
    _progress = .0
    _asked_for_space = false

func cancel(work: Runner) -> void:
    if _visitor==work: clear()

func _valid(app) -> bool:
    return _visitor and app.db.area==_room and _visitor.job==_job and _visitor.wants_entry() \
        and app.modules.crew.by_visitor.get(_visitor.name)==_visitor

func refresh(app, island: bool) -> void:
    if not _visitor: return
    if not _valid(app):
        if _visitor.entry==Runner.Entry.CROSSING:
            _visitor.entry = Runner.Entry.OUTSIDE
            app.stage.visitors[_visitor.name].actor.hide()
        clear()
    elif notice:
        notice.visible = island

func _decide(allow: bool, app, card: Notice) -> void:
    if card!=notice or not card.is_visible_in_tree() or card.let_in.disabled or not _valid(app): return
    if app.mode or app.busy or app.monitors.is_focused() or app.carry.dragging or app.stage.flight.active: return
    if not allow:
        _visitor.entry = Runner.Entry.LATER
        clear()
        return
    _visitor.entry = Runner.Entry.CROSSING
    _delay = .0
    card.hide()
    card.queue_free()
    notice = null

func visit(app, work: Runner, guest: Dictionary, dt: float) -> void:
    if _visitor and _visitor!=work: return
    var world = app.stage
    if not _visitor:
        _visitor = work
        _job = work.job
        _room = app.db.area
        # Allow time for the walk up to this particular house, even when
        # a fast-travel landing brought the player straight inside.
        var front: Dictionary = world.destination(_room)
        _delay = 1.05
        if front and front.area==work.area:
            _delay = clampf(Courtesy._position(guest.actor).distance_to(front.spot)/4.8,.64,1.48)
    if work.entry==Runner.Entry.CROSSING:
        _enter(app,work,guest,dt)
        return
    _delay -= dt
    if _delay>0.: return
    if not notice:
        notice = Notice.new()
        app.ui.play_top.add_child(notice)
        notice.setup(work,app.db.projects.get(work.project,{}).get("name","Personal"))
        notice.decided.connect(_decide.bind(app,notice))
    notice.advance(dt,app.sound)

func _clear_lane(world, guest: Dictionary, at: Vector2) -> bool:
    return at.distance_to(Courtesy._position(world.player))>=.94 and Courtesy._other_clear(world,guest,at) \
        and world.db.native.can_stand(_room,at,Courtesy.RADIUS)

func _enter(app, work: Runner, guest: Dictionary, dt: float) -> void:
    var world = app.stage
    if not _landing.is_finite():
        _delay -= dt
        if _delay>0.: return
        var threshold := Vector2(0,app.db.dimensions(_room).y-.37)
        var side := -1. if app.db.player.x>0. else 1.
        for x: float in [0.,side*.6,-side*.6]:
            var spot := threshold+Vector2.RIGHT*x
            if _clear_lane(world,guest,spot):
                _landing = spot
                break
        if not _landing.is_finite():
            # Never fall back to a free spot by the player or across a wall.
            if not _asked_for_space:
                app.toast(L10n.text("Make a little room by the door."),"home")
                _asked_for_space = true
            _delay = .25
            return
        if _progress==.0: app.sound.cue("door")
        guest.passing.place(world,guest,_landing)
        guest.actor.rotation.y = PI
    elif not _clear_lane(world,guest,_landing):
        guest.actor.hide()
        _landing = Vector2.INF
        return
    # Walk the short section through the arch before handing control to
    # the floor planner. Its walkable rectangle starts inside the sill.
    _progress = minf(1.,_progress+dt/CROSS_TIME)
    guest.actor.position.z = _landing.y+.88*(1.-_progress)
    guest.vel = Vector2.UP*(.88/CROSS_TIME)
    guest.passing.speed = guest.vel.length()
    guest.actor.show()
    guest.passing._opacity(world,guest,1.-smoothstep(0.,.54,_progress))
    if _progress<1.: return
    guest.parked = false
    work.area = _room
    # A first question can arrive during travel, before the courier had a
    # chance to take up a post. Don't summon them a second time on arrival.
    if not work.work_area or work.follows_player():
        work.work_area = _room
        work.home = _landing
    work.entry = Runner.Entry.LOCAL
    work.reset_route()
    clear()
