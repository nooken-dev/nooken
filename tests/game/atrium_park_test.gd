extends "res://qa/ui_test.gd"
## Parks, pitches and the WC, as a player uses them: walk up to each, see the E prompt,
## press E and check what happens. The place is fake, made of contract-named markers:
## a WC with its door and lamp, a swing, a slide, a bench, a fountain and a small pitch.

const World := preload("res://plugins/bundled/atrium_world.gd")
const Park := preload("res://plugins/bundled/atrium_park.gd")
const Sounds := preload("res://plugins/bundled/atrium_park/comic_sounds.gd")

var stage
var world
var park
var scenery: Node3D
var me := Vector3.ZERO



func _init() -> void:
    plugins_on = GIDEON_BAY_PLUGINS

func step(words: String) -> void:
    print("STEP ", words)


func _wait(seconds: float) -> void:
    await create_timer(seconds).timeout


func _until(test: Callable, seconds: float) -> bool:
    var deadline := Time.get_ticks_msec() + int(seconds * 1000.)
    while Time.get_ticks_msec() < deadline:
        if test.call(): return true
        await process_frame
    return test.call()


func _marker(parent: Node, part_name: String, at: Vector3, yaw := 0.) -> Node3D:
    var node := Node3D.new()
    node.name = part_name
    parent.add_child(node)
    node.global_position = at
    node.global_rotation.y = yaw
    return node


func _rescan() -> void:
    world._scan_key = ""
    world._scan_wait = 0.
    await process_frame
    await process_frame
    await process_frame


## Walk to a point the way a player does, by the footpath. Where the ground is blocked,
## step there directly so the rest of the check still runs.
func _walk_to(at: Vector3) -> void:
    var target := Vector2(at.x, at.z)
    if stage.footpath.go(target):
        await _until(func(): return not stage.footpath.active, 7.5)
        stage.footpath.cancel()
    if db.player.distance_to(target) > .35:
        print("T footpath stopped %.2f m short; stepping to %s" % [db.player.distance_to(target), target])
        stage.arrive(db.area, target, db.heading)
    await _wait(.35)


func _peak(data: PackedFloat32Array) -> float:
    var peak := 0.
    for value in data: peak = maxf(peak, absf(value))
    return peak


func _sounds() -> void:
    step("Every comic sound is made from maths, audible and never clipping")
    for kind: String in Sounds.KINDS:
        var data := Sounds.samples(kind)
        var peak := _peak(data)
        check(data.size() > Sounds.RATE / 10 and peak > .05 and peak <= 1., "The %s sound plays · %.2f s, peak %.2f" % [kind, float(data.size()) / Sounds.RATE, peak])
    check(Sounds.stream("wee") == Sounds.stream("wee"), "Each sound is rendered once")


var _taken: Array[Vector2] = []


## An open place near `prefer` where every point at `offsets` from it can be stood on, clear of
## the other test pieces. The test island has gifts, trees and shore, so look around for one.
func _spot(prefer: Vector2, offsets: Array) -> Vector2:
    for ring in range(0, 40):
        for index in 16:
            var at := prefer + Vector2.RIGHT.rotated(index * TAU / 16.) * ring
            if _taken.any(func(other: Vector2): return other.distance_to(at) < 7.): continue
            var open := true
            for offset: Vector2 in [Vector2.ZERO] + offsets:
                var point: Vector2 = at + offset
                if not db.native.can_stand(db.area, point, stage.RADIUS * 1.5) or (db.outdoors(db.area) and not stage.bay.can_walk(point)):
                    open = false
                    break
            if open:
                _taken.append(at)
                return at
    check(false, "Find open ground for a test piece near %s" % prefer)
    _taken.append(prefer)
    return prefer


func _ground(at: Vector2, lift := 0.) -> Vector3:
    return Vector3(at.x, stage.altitude(at) + lift, at.y)


func _place() -> void:
    scenery = Node3D.new()
    scenery.name = "QaPark"
    stage.room_shell.add_child(scenery)
    me = stage.player.global_position
    var here := Vector2(me.x, me.z)
    _taken.append(here)
    # A WC: you stand 0.7 m in front of the seat; the door is 1.2 m in front of it.
    var wc := _spot(here + Vector2(6., 0.), [Vector2(0., -2.), Vector2(0., -4.3)]) + Vector2(0., .7)
    _marker(scenery, "Spot_wc_7", _ground(wc, .38), PI)
    _marker(scenery, "Slide_wc7_x_m122", _ground(wc + Vector2(0., -1.2)))
    var lamp := MeshInstance3D.new()
    lamp.name = "Lamp_wc7"
    lamp.mesh = BoxMesh.new()
    scenery.add_child(lamp)
    lamp.global_position = _ground(wc + Vector2(.7, -1.2), 2.)
    # A swing frame; its seat hangs 2.13 m below the bar, 1 m west of where you stand.
    var swing := _spot(here + Vector2(-6., 0.), [Vector2(-1., 0.)]) + Vector2(-1., 0.)
    var frame := _marker(scenery, "Swing_x_174_41", _ground(swing, 2.7))
    _marker(frame, "Spot_swing_t1", _ground(swing, .57))
    # A slide: ladder, top of the chute, foot of the chute, all facing +Z.
    var slide := _spot(here + Vector2(0., 7.), [Vector2(0., .6), Vector2(0., 6.95), Vector2(0., 3.)]) + Vector2(0., .6)
    _marker(scenery, "Spot_slide_t", _ground(slide))
    _marker(scenery, "Spot_slidetop_t", _ground(slide, 2.07) + Vector3(0., 0., .9))
    _marker(scenery, "Spot_slidefoot_t", _ground(slide + Vector2(0., 5.6), .1))
    var bench := _spot(here + Vector2(-6., -6.), [Vector2(0., -.8)]) + Vector2(0., -.8)
    _marker(scenery, "Spot_bench_t", _ground(bench))
    var fountain := _spot(here + Vector2(7., -7.), [Vector2(3., 0.)]) + Vector2(3., 0.)
    _marker(scenery, "Spot_fountain_t", _ground(fountain))
    # A small pitch, goals 4 m either side of the kick-off spot.
    var kickoff := _spot(here + Vector2(0., -9.), [Vector2(-3., 0.), Vector2(-.85, 0.), Vector2(0., -2.), Vector2(0., 1.5), Vector2(3., 0.)])
    var home := _ground(kickoff)
    _marker(scenery, "Spot_ball_t", home)
    _marker(scenery, "Spot_goal_t_east", home + Vector3(4., 0., 0.), -PI / 2.)
    _marker(scenery, "Spot_goal_t_west", home + Vector3(-4., 0., 0.), PI / 2.)
    print("T pieces wc %s swing %s slide %s bench %s fountain %s pitch %s" % [wc, swing, slide, bench, fountain, kickoff])
    await _rescan()
    await _wait(.2)
    check(park.slides.size() == 1 and park.seats.size() == 2 and park.fountains.size() == 1 and park.pitches.size() == 1,
        "The park parts are found · %d slides, %d seats, %d fountains, %d pitches" % [park.slides.size(), park.seats.size(), park.fountains.size(), park.pitches.size()])
    var pitch: Dictionary = park.pitches.get("t", {})
    check(pitch.get("goals", []).size() == 2 and is_instance_valid(pitch.get("ball")), "The pitch has two goals and a ball")
    check(scenery.get_node("Spot_bench_t").has_node("ParkBench") and scenery.get_node("Spot_fountain_t").has_node("ParkSpray"),
        "A bench is built at its marker and the fountain sprays")


func _wc() -> void:
    var seat: Node3D = scenery.get_node("Spot_wc_7")
    var door: Dictionary = world.slides.filter(func(part): return part.id == "wc7").front()
    var paint: StandardMaterial3D = world.lamps.filter(func(part): return part.id == "wc7").front().paint[0]
    step("Walk up to the toilet: the door slides open, the lamp is green")
    stage.arrive(db.area, Vector2(seat.global_position.x, seat.global_position.z - 5.), 0.)
    await _wait(.4)
    check(door.open < .1 and paint.emission.is_equal_approx(World.FREE), "Door shut and lamp green from outside")
    await _walk_to(seat.global_position + Vector3(0., 0., -.7))
    check(door.open > .6, "The sliding door opens as you walk up · %.2f" % door.open)
    check(stage.driving.controls() == "E · Use the toilet", "The banner offers the toilet · " + stage.driving.controls())
    step("E: sit on the toilet")
    await keyboard(KEY_E)
    await _wait(1.)
    check(world.using.get("kind") == "wc" and stage.player_action == "sit", "E sits you on the toilet")
    check(Vector2(stage.player.global_position.x - seat.global_position.x, stage.player.global_position.z - seat.global_position.z).length() < .1,
        "You sit on the seat")
    check(world.last_sound == "wee", "A wee · " + world.last_sound)
    check(paint.emission.is_equal_approx(World.BUSY), "The lamp turns red: busy")
    await _wait(.6)
    check(door.open < .3, "The door slides shut behind you · %.2f" % door.open)
    await _until(func(): return world.last_sound == "poo", 3.)
    check(world.last_sound == "poo", "Then a poo · " + world.last_sound)
    step("E: flush and get up")
    await keyboard(KEY_E)
    check(world.using.is_empty() and world.last_sound == "flush" and stage.player_action == "", "E flushes and you stand up")
    await _wait(.3)
    check(paint.emission.is_equal_approx(World.FREE), "The lamp is green again")


func _swing() -> void:
    var seat: Node3D = scenery.get_node("Swing_x_174_41/Spot_swing_t1")
    step("Walk up to the swing")
    await _walk_to(Vector3(seat.global_position.x + 1., 0., seat.global_position.z))
    check(stage.driving.controls() == "E · Sit on the swing", "The banner offers the swing · " + stage.driving.controls())
    step("E: sit on the swing and swing")
    await keyboard(KEY_E)
    await _wait(.9)
    check(park.using.get("kind") == "seat" and stage.player_action == "sit" and game.plugins.walking_held(), "E sits you on the swing")
    if park.using.is_empty():
        game.close_all()
        return
    var frame: Transform3D = park._seat_frame(park.using.seat)
    _seat_gap = 0.
    check(stage.player.global_position.distance_to(frame.origin) < .08, "You are on the seat · %.2f m" % stage.player.global_position.distance_to(frame.origin))
    var at: Vector3 = stage.player.global_position
    var moved := 0.
    var until := Time.get_ticks_msec() + 1500
    while Time.get_ticks_msec() < until:
        await process_frame
        moved = maxf(moved, stage.player.global_position.distance_to(at))
        check_seat_follow(frame)
    check(moved > .3, "You swing with it · moved up to %.2f m" % moved)
    check(_seat_gap < .12, "You stay on the seat as it swings · %.2f m at most" % _seat_gap)
    check(stage.driving.controls() == "E · Get off", "The banner says how to get off · " + stage.driving.controls())
    await keyboard(KEY_E)
    await _wait(.2)
    check(park.using.is_empty() and stage.player_action == "" and not game.plugins.walking_held() and is_zero_approx(stage.player.rotation.x),
        "E gets off and you stand up straight")


var _seat_gap := 0.


# How far the player strays from the moving swing seat, for the check after swinging.
func check_seat_follow(_frame: Transform3D) -> void:
    if park.using.is_empty(): return
    var now: Transform3D = park._seat_frame(park.using.seat)
    _seat_gap = maxf(_seat_gap, stage.player.global_position.distance_to(now.origin))


func _slide() -> void:
    var ladder: Node3D = scenery.get_node("Spot_slide_t")
    var top: Node3D = scenery.get_node("Spot_slidetop_t")
    var foot: Node3D = scenery.get_node("Spot_slidefoot_t")
    step("Walk up to the slide's ladder")
    await _walk_to(ladder.global_position + Vector3(0., 0., -.6))
    check(stage.driving.controls() == "E · Go down the slide", "The banner offers the slide · " + stage.driving.controls())
    step("E: climb up and whoosh down")
    await keyboard(KEY_E)
    var high := await _until(func(): return stage.player.global_position.y > top.global_position.y - .3, Park.CLIMB_TIME + .5)
    check(high and park.using.get("kind") == "slide", "You climb to the top · %.2f m up" % (stage.player.global_position.y - ladder.global_position.y))
    var sliding := await _until(func(): return park.last_sound == "wheee", Park.PERCH_TIME + 1.)
    check(sliding and stage.player_action == "sit", "You sit and slide down, wheee")
    var half := await _until(func(): return stage.player.global_position.z > top.global_position.z + 1.5, Park.SLIDE_TIME)
    check(half and stage.player.global_position.y < top.global_position.y - .2, "Down the chute · %.2f m high" % stage.player.global_position.y)
    await _until(func(): return park.using.is_empty(), Park.SLIDE_TIME + .5)
    var landing := Vector2(foot.global_position.x, foot.global_position.z + .75)
    var open: bool = db.native.can_stand(db.area, landing, stage.RADIUS)
    check(park.using.is_empty() and park.slid == 1 and stage.player_action == "", "At the bottom you hop off")
    if open: check(db.player.distance_to(landing) < .05, "You land at the foot of the slide")
    else: print("T the test island has no open ground at the slide foot; landing stayed at the ladder")


func _bench() -> void:
    var bench: Node3D = scenery.get_node("Spot_bench_t")
    step("Walk up to the bench")
    await _walk_to(bench.global_position + Vector3(0., 0., .8))
    check(stage.driving.controls() == "E · Sit on the bench", "The banner offers the bench · " + stage.driving.controls())
    await keyboard(KEY_E)
    await _wait(.8)
    var frame: Transform3D = park._seat_frame(park.using.get("seat", {"kind": "bench", "node": bench}))
    check(park.using.get("kind") == "seat" and stage.player_action == "sit" and stage.player.global_position.distance_to(frame.origin) < .08,
        "E sits you on the bench")
    await keyboard(KEY_E)
    check(park.using.is_empty(), "E stands up")
    # Jumping somewhere else on the map while seated gets you up too.
    var back: Vector2 = db.player
    await keyboard(KEY_E)
    await _wait(.5)
    stage.arrive(db.area, back + Vector2(4., 0.), db.heading, false)
    await _wait(.2)
    check(park.using.is_empty() and stage.player_action != "sit", "Moving away from the bench stands you up")


func _fountain() -> void:
    var fountain: Node3D = scenery.get_node("Spot_fountain_t")
    step("Walk up to the fountain")
    await _walk_to(fountain.global_position + Vector3(-3., 0., 0.))
    check(stage.driving.controls() == "E · Splash in the fountain", "The banner offers a splash · " + stage.driving.controls())
    await keyboard(KEY_E)
    check(park.splashes == 1 and park.last_sound == "splash", "E splashes")


func _football() -> void:
    var pitch: Dictionary = park.pitches.t
    var home: Vector3 = pitch.kickoff.global_position
    await _until(func(): return pitch.vel.length() < .01, 2.)
    check(Vector2(pitch.pos.x - home.x, pitch.pos.z - home.z).length() < .05 and absf(pitch.pos.y - stage.altitude(Vector2(home.x, home.z)) - Park.BALL_RADIUS) < .05,
        "The ball rests on the kick-off spot")
    step("Walk up to the ball")
    stage.arrive(db.area, Vector2(home.x - 3., home.z), PI / 2.)
    await _wait(.3)
    await _walk_to(home + Vector3(-.85, 0., 0.))
    check(stage.driving.controls() == "E · Kick the ball", "The banner offers a kick · " + stage.driving.controls())
    var before: String = park.score_text(pitch)
    step("E: kick it into the goal")
    await keyboard(KEY_E)
    check(park.kicks == 1 and park.last_sound == "kick", "E kicks the ball")
    var scored := await _until(func(): return park.goals == 1, 2.5)
    check(scored and park.scores.get("t_east", 0) == 1, "It goes in the goal ahead · score %s" % park.score_text(pitch))
    check(park.score_text(pitch) != before and (pitch.board as Label3D).text.contains("GOAL"), "The score goes up · " + (pitch.board as Label3D).text.replace("\n", " "))
    await _wait(.5)
    var net: Vector3 = pitch.pos
    check(net.x > home.x + 4. and net.x < home.x + 4. + Park.NET_DEPTH + .4, "The net catches it · %.2f m past the line" % (net.x - home.x - 4.))
    step("The ball comes back to the middle")
    var back := await _until(func(): return park.respawns == 1, Park.RESPAWN + 1.)
    await _until(func(): return pitch.vel.length() < .01, 2.)
    check(back and Vector2(pitch.pos.x - home.x, pitch.pos.z - home.z).length() < .1, "It respawns at the kick-off spot")
    check((pitch.board as Label3D).text == park.score_text(pitch), "The board shows the score · " + (pitch.board as Label3D).text)
    step("Dribble: walk into the ball")
    stage.arrive(db.area, Vector2(home.x, home.z - 2.), 0.)
    await _wait(.3)
    var start := Vector2(pitch.pos.x, pitch.pos.z)
    stage.footpath.go(Vector2(home.x, home.z + 1.5))
    await wait_for_walk()
    await _wait(.4)
    check(Vector2(pitch.pos.x, pitch.pos.z).distance_to(start) > .3, "Walking into the ball pushes it along · %.2f m" % Vector2(pitch.pos.x, pitch.pos.z).distance_to(start))
    step("A ball kicked off the pitch comes back too")
    pitch.vel = Vector3(0., 1., 16.)
    var out := await _until(func(): return park.respawns == 2, 4.)
    await _until(func(): return pitch.vel.length() < .01, 2.)
    check(out and Vector2(pitch.pos.x - home.x, pitch.pos.z - home.z).length() < .1, "Out of the pitch, it respawns in the middle")


func exercise():
    root.size = Vector2i(1280, 800)
    await boot()
    stage = game.stage
    game.force_input = true
    game.close_all()
    await process_frame
    world = game.plugins.plugin(World.ID)
    park = game.plugins.plugin(Park.ID)
    check(world != null and park != null, "Place details and parks are on by default")
    if not world or not park:
        await done()
        return
    _sounds()
    await _place()
    await _wc()
    await _swing()
    await _slide()
    await _bench()
    await _fountain()
    await _football()
    scenery.free()
    await _rescan()
    await _wait(.2)
    check(park.slides.is_empty() and park.pitches.is_empty() and stage.driving.hint == "", "Leaving the park behind clears it")
    await done()
