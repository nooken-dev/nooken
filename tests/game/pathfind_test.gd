extends "res://qa/ui_test.gd"
## Click anywhere and the character finds its way: around walls, into a room by its
## door, around a piece just placed in Builder, and as close as it can get to a spot it
## can't reach, with the marker showing that. The island uses the native planner with
## the new nearest-spot fallback; a place with a walk map plans on the walk grid.
##
## Set GIDEON_BAY_ZIP and GIDEON_BAY_SAVE (a copy of a real save) to check Gideon Bay's
## Atrium floor and town street too. Without them only the island is checked.

const BAY := "gideon.bay"
const PLACE := "gideon.atrium-island:island"
const AREA := "@gideon_atrium_island_island"

var stage
var path
var notices: Array[String] = []



func _init() -> void:
    plugins_on = GIDEON_BAY_PLUGINS

func step(words: String) -> void:
    print("STEP ", words)


func exercise():
    await boot()
    _attach()
    await _island()
    var zip := OS.get_environment("GIDEON_BAY_ZIP")
    var save := OS.get_environment("GIDEON_BAY_SAVE")
    if zip and save:
        await game.shutdown()
        await _close()
        await _gideon_bay(zip, save)
    else:
        print("NOTE GIDEON_BAY_ZIP and GIDEON_BAY_SAVE are not set; only the island is checked")
    await done()


func _attach() -> void:
    game.force_input = true
    stage = game.stage
    path = stage.footpath
    notices.clear()
    path.blocked.connect(func(reason): notices.append(reason))


## Walk to `to` frame by frame. Returns what happened: whether the walk ended where it
## should, the planned corners, the distance walked and whether the marker said "can't reach".
func _walk(to: Vector2, dt := 1. / 60.) -> Dictionary:
    var start: Vector2 = db.player
    var result := {"started": false, "safe": true, "walked": 0., "route": PackedVector2Array(), "short": false, "end": start}
    notices.clear()
    if not path.go(to): return result
    result.started = true
    var waited := Time.get_ticks_msec()
    while path.active and path._route.is_empty() and Time.get_ticks_msec() - waited < 4000:
        stage.walk(dt, Vector2.ZERO, false)
        await process_frame
    result.route = PackedVector2Array([start]) + path._route
    result.short = path.short
    result.marker_blocked = path._ink.get_shader_parameter("blocked") == true
    for i in 6000:
        if not path.active: break
        var old: Vector2 = db.player
        stage.walk(dt, Vector2.ZERO, false)
        var p: Vector2 = db.player
        result.walked += old.distance_to(p)
        if not db.native.can_stand(db.area, p, stage.RADIUS - .01) or not stage.walkable(db.area, p, stage.RADIUS - .02):
            print("Unsafe step ", old, " -> ", p)
            result.safe = false
            break
        if i % 40 == 0: await process_frame
    result.end = db.player
    result.done = not path.active
    return result


func _length(route: PackedVector2Array) -> float:
    var total := 0.
    for i in range(1, route.size()): total += route[i - 1].distance_to(route[i])
    return total


## No zig-zag: no two sharp turns the opposite way round within a metre of each other.
func _smooth(route: PackedVector2Array) -> bool:
    var last_turn := 0.
    var since := INF
    for i in range(1, route.size() - 1):
        var a := route[i] - route[i - 1]
        var b := route[i + 1] - route[i]
        since += a.length()
        if a.length() < .001 or b.length() < .001: continue
        var turn := a.angle_to(b)
        if absf(turn) < .35: continue
        if last_turn != 0. and signf(turn) != signf(last_turn) and since < 1.: return false
        last_turn = turn
        since = 0.
    return true


func _line_blocked(a: Vector2, b: Vector2) -> bool:
    for k in range(1, 40):
        var p := a.lerp(b, k / 40.)
        if not db.native.can_stand(db.area, p, stage.RADIUS) or not stage.walkable(db.area, p, stage.RADIUS): return true
    return false


func _report(name: String, r: Dictionary, to: Vector2) -> void:
    print("NOTE %s: from %s to %s, ended %s, walked %.1f m (straight %.1f m), %d corners, short %s" % [name,
        r.route[0] if r.route.size() else Vector2.INF, to, r.end, r.walked, r.route[0].distance_to(to) if r.route.size() else 0.,
        r.route.size(), r.short])


# --- The island: native routes, plus the nearest spot when a click can't be reached ------

func _island() -> void:
    var land: String = "bay_" + db.native.uid()
    var put := [
        # A short wall across the way from (0, -1) to (0, -7).
        db.create("wall", "qa_wall_a", Vector2(-1, -4), 0., 0, land),
        db.create("wall", "qa_wall_b", Vector2(1, -4), 0., 0, land),
        # A room with a doorway on its south side, x 4 to 8, z -2 to 2.
        db.create("wall", "qa_room_n1", Vector2(5, -2), 0., 0, land),
        db.create("wall", "qa_room_n2", Vector2(7, -2), 0., 0, land),
        db.create("wall", "qa_room_w1", Vector2(4, -1), PI * .5, 0, land),
        db.create("wall", "qa_room_w2", Vector2(4, 1), PI * .5, 0, land),
        db.create("wall", "qa_room_e1", Vector2(8, -1), PI * .5, 0, land),
        db.create("wall", "qa_room_e2", Vector2(8, 1), PI * .5, 0, land),
        db.create("wall", "qa_room_s1", Vector2(5, 2), 0., 0, land),
        # A shut box, x -8 to -4, z -2 to 2: nothing inside can be reached.
        db.create("wall", "qa_box_n1", Vector2(-7, -2), 0., 0, land),
        db.create("wall", "qa_box_n2", Vector2(-5, -2), 0., 0, land),
        db.create("wall", "qa_box_s1", Vector2(-7, 2), 0., 0, land),
        db.create("wall", "qa_box_s2", Vector2(-5, 2), 0., 0, land),
        db.create("wall", "qa_box_w1", Vector2(-8, -1), PI * .5, 0, land),
        db.create("wall", "qa_box_w2", Vector2(-8, 1), PI * .5, 0, land),
        db.create("wall", "qa_box_e1", Vector2(-4, -1), PI * .5, 0, land),
        db.create("wall", "qa_box_e2", Vector2(-4, 1), PI * .5, 0, land),
    ]
    var issue: String = db.change({"islands": {land: {"name": "Pathways", "style": "coral"}}, "put": put})
    check(not issue, "Build a wall, a room with a doorway and a shut box on a test island " + issue)
    if issue: return
    game.set_process(false)

    step("Island: click beyond a wall")
    stage.arrive(land, Vector2(0, -1), 0.)
    for i in 4: await process_frame
    var to := Vector2(0, -7)
    check(_line_blocked(db.player, to), "The straight line to the click goes through the wall")
    var r: Dictionary = await _walk(to)
    _report("island wall", r, to)
    var ratio: float = r.walked / Vector2(0, -1).distance_to(to)
    check(r.started and r.safe and r.done and r.end.distance_to(to) < .05, "A click through a wall reaches the other side")
    check(ratio < 1.6 and _smooth(r.route), "The way round is short (%.2fx the straight line) and doesn't zig-zag" % ratio)

    step("Island: click inside a room from behind its back wall")
    stage.arrive(land, Vector2(6, -4), 0.)
    to = Vector2(6, 0)
    r = await _walk(to)
    _report("island room", r, to)
    var through_door: bool = r.route.size() > 2 and Array(r.route).any(func(p: Vector2): return p.y > 2.)
    check(r.started and r.safe and r.done and r.end.distance_to(to) < .05 and through_door, "A click inside a room goes in through its doorway")

    step("Island: click inside a shut box")
    stage.arrive(land, Vector2(-6, -5), 0.)
    to = Vector2(-6, 0)
    r = await _walk(to)
    _report("island box", r, to)
    check(r.started and r.safe and r.done and r.short and r.marker_blocked and notices.size() == 1,
        "An unreachable click walks to the nearest spot and marks the click as out of reach")
    var outside: bool = absf(r.end.x + 6.) > 2. or absf(r.end.y) > 2.
    check(outside and r.end.distance_to(to) < 3.2, "It stops just outside the box, nearest the click (%s)" % r.end)

    step("Island: place a piece on the way, then click again")
    stage.arrive(land, Vector2(11, -1), 0.)
    to = Vector2(11, 3)
    check(not _line_blocked(db.player, to), "The way is clear before building")
    issue = db.change({"put": [db.create("wall", "qa_new_wall", Vector2(11, 1), 0., 0, land)]})
    for i in 4: await process_frame
    check(not issue and _line_blocked(db.player, to), "A wall placed in Builder now stands in the way " + issue)
    r = await _walk(to)
    _report("island new piece", r, to)
    check(r.started and r.safe and r.done and r.end.distance_to(to) < .05 and r.route.size() > 2,
        "The next click routes around the newly placed piece")
    game.set_process(true)
    stage.home()


# --- Gideon Bay: the walk grid in a place with a walk map -------------------------------

func _gideon_bay(zip: String, fixture: String) -> void:
    var profile := profile_root().path_join("pathfind-%d" % Time.get_ticks_usec())
    _copy(fixture, profile)
    step("Start a copy of a real save and install Gideon Bay")
    await boot(profile)
    _attach()
    var problem: String = game.plugins.install_package(zip)
    if problem.is_empty(): problem = game.plugins.set_enabled(BAY, true)
    check(problem.is_empty(), "Install and turn on Gideon Bay " + problem)
    for i in 4: await process_frame
    game.locations.choose(PLACE)
    for i in 400:
        if db.location_of(db.area) == PLACE and not game.busy: break
        await create_timer(.05).timeout
    check(db.area == AREA, "In Gideon Bay")
    if db.area != AREA: return
    var grid = path._grid
    for i in 200:
        path.steer(0., Vector2.ZERO, false)
        if grid.sync(): break
        await create_timer(.05).timeout
    check(grid.ready and grid.has_map(), "The walk grid is built from the place's walk map")
    var started := Time.get_ticks_usec()
    grid.prepare(stage, "")
    grid.prepare(stage, AREA)
    while not grid.sync(): await process_frame
    print("NOTE building the walk grid took %d ms" % ((Time.get_ticks_usec() - started) / 1000))
    game.set_process(false)

    step("Atrium floor: click just outside the office wall")
    var from := Vector2(-8., -17.)
    var to := Vector2(-8.6, -10.7)
    await _put(from)
    check(_line_blocked(from, to), "The straight line from the office goes through its wall")
    var r: Dictionary = await _walk(to)
    _report("office wall", r, to)
    check(r.started and r.safe and r.done and r.end.distance_to(to) < .1 and not r.short,
        "Atrium: a click through the office wall walks out by the door and round to it")

    step("Atrium floor: a detour with an obvious short way round")
    await _put(from)
    to = Vector2(-19.5, -7.4)
    r = await _walk(to)
    _report("office detour", r, to)
    var ratio: float = r.walked / from.distance_to(to)
    check(r.started and r.safe and r.done and r.end.distance_to(to) < .1, "Atrium: the click on the far side is reached")
    check(ratio < 1.6 and _smooth(r.route), "Atrium: the way round is %.2fx the straight line and doesn't zig-zag" % ratio)

    step("Town street: click on the far side of a building")
    from = Vector2(-60., 40.)
    to = Vector2(-75.9, 59.1)
    await _put(from)
    check(_line_blocked(from, to), "The straight line goes through a building")
    r = await _walk(to)
    _report("town building", r, to)
    ratio = r.walked / from.distance_to(to)
    check(r.started and r.safe and r.done and r.end.distance_to(to) < .1 and ratio < 1.6 and _smooth(r.route),
        "Town: walks round the building to the click (%.2fx the straight line)" % ratio)

    step("Town street: click into the middle of a building")
    await _put(from)
    to = Vector2(-73.5, 53.2)
    r = await _walk(to)
    _report("town inside building", r, to)
    check(r.started and r.safe and r.done and r.short and r.marker_blocked and notices.size() == 1,
        "Town: a click inside a building walks to the nearest spot and marks the click as out of reach")
    check(r.end.distance_to(to) < 5. and stage.walkable(db.area, r.end, stage.RADIUS),
        "Town: it stops on open ground beside the building (%.1f m from the click)" % r.end.distance_to(to))

    step("Town street: place a piece on the way, then click again")
    from = Vector2(-60., 40.)
    var clear := Vector2.INF
    for offset: Vector2 in [Vector2(0, 8), Vector2(8, 0), Vector2(0, -8), Vector2(-8, 0), Vector2(6, 6)]:
        if not _line_blocked(from, from + offset) and stage.walkable(db.area, from + offset, stage.RADIUS + .5):
            clear = from + offset
            break
    check(clear.is_finite(), "Find a clear stretch of street")
    if clear.is_finite():
        await _put(from)
        var mid := from.lerp(clear, .5)
        var yaw := atan2(clear.x - from.x, clear.y - from.y)
        problem = db.change({"put": [db.create("wall", "qa_street_wall", mid, yaw, 0, AREA)]})
        for i in 4: await process_frame
        check(problem.is_empty() and _line_blocked(from, clear), "A wall placed in Builder blocks the street " + problem)
        r = await _walk(clear)
        _report("town new piece", r, clear)
        check(r.started and r.safe and r.done and r.end.distance_to(clear) < .1 and r.route.size() > 2,
            "Town: the next click routes around the new piece")
        db.change({"remove": ["qa_street_wall"]})
        for i in 4: await process_frame
        await _put(from)
        r = await _walk(clear)
        check(r.done and r.route.size() == 2, "Town: once the piece is gone, the walk is straight again")
    game.set_process(true)


func _put(at: Vector2) -> void:
    path.cancel()
    db.player = at
    stage.velocity = Vector2.ZERO
    for i in 2: await process_frame


func _close() -> void:
    game.queue_free()
    game = null
    db = null
    await process_frame
    await process_frame


func _copy(from: String, to: String) -> void:
    DirAccess.make_dir_recursive_absolute(to)
    for name: String in DirAccess.get_files_at(from):
        DirAccess.copy_absolute(from.path_join(name), to.path_join(name))
    for name: String in DirAccess.get_directories_at(from):
        _copy(from.path_join(name), to.path_join(name))
