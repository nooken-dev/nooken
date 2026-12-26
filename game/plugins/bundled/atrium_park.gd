extends Node
## Parks and pitches in a place, as in the Gideon Atrium's town: slides, swings, benches,
## fountains and a football pitch you can play on. A place marks them with empty nodes,
## read through the place details plugin (atrium_world.gd) with the same name rules:
##   Spot_slide_<id>          the foot of a slide's ladder, where E is pressed
##   Spot_slidetop_<id>       the top of its chute, facing down it
##   Spot_slidefoot_<id>      the bottom of its chute
##   Spot_swing_<id>          a swing seat (a child of a Swing_ part, so it swings)
##   Spot_bench_<id>          a bench, built here, facing the way a sitter looks
##   Spot_fountain_<id>       the middle of a fountain basin
##   Spot_ball_<pitch>        a pitch's kick-off spot; the ball starts and respawns here
##   Spot_goal_<pitch>_<side> the middle of a goal mouth on its line, +Z into the pitch
## E uses the nearest one. Walking into the ball dribbles it; E kicks it at the goal ahead.

const ID := "puffin.atrium_park"
const MANIFEST := {"id": ID, "name": "Parks and pitches", "version": "1.0.0", "min_game_version": "1.6.0",
	"description": "Slides, swings, benches, fountains and football in places that mark them.",
	"permissions": []}
const BADGE := "travel"
const World := preload("res://plugins/bundled/atrium_world.gd")
const Sounds := preload("res://plugins/bundled/atrium_park/comic_sounds.gd")

const REACH := 1.3
const BALL_REACH := 1.2
const FOUNTAIN_REACH := 4.6
## Climb the ladder, sit at the top, then slide down, in seconds.
const CLIMB_TIME := 1.4
const PERCH_TIME := .45
const SLIDE_TIME := 1.3
const BENCH_HEIGHT := .45
const BALL_RADIUS := .22
## A goal mouth: half its width, its height and how deep the net is, in metres.
const GOAL_HALF := 2.25
const GOAL_HIGH := 2.0
const NET_DEPTH := .7
## The ball comes back to the kick-off spot this long after a goal, or after leaving the pitch.
const RESPAWN := 2.4
const OUT_TIME := 1.2
const OUT := 11.5
const KICK := 9.5
const GRAVITY := 9.8

var _app
var _manager
## The parts found in the current place.
var slides: Array[Dictionary] = []
var seats: Array[Dictionary] = []
var fountains: Array[Dictionary] = []
var pitches: Dictionary = {}
## What the player is doing now: a slide or a seat. Empty while walking.
var using: Dictionary = {}
## Goals scored per goal id; kept while the place rebuilds.
var scores: Dictionary = {}
var goals := 0
var kicks := 0
var respawns := 0
var slid := 0
var splashes := 0
var last_sound := ""
var _seen := ""
var _hint := ""
var _voice: AudioStreamPlayer
var _ball_voice: AudioStreamPlayer
var _made: Array[Node] = []


func activate(app, manager) -> void:
	_app = app
	_manager = manager
	# After the place details (10), which set the walking banner first.
	process_priority = 11
	manager.add_hook(ID, &"take_keys", _key)
	manager.add_hook(ID, &"hold_walking", func() -> bool: return not using.is_empty())
	_voice = AudioStreamPlayer.new()
	_voice.volume_db = -5.
	add_child(_voice)
	_ball_voice = AudioStreamPlayer.new()
	_ball_voice.volume_db = -6.
	add_child(_ball_voice)


func deactivate() -> void:
	_stand()
	_clear()
	if _app and _app.stage and _app.stage.driving.hint == _hint: _app.stage.driving.hint = ""


func _clear() -> void:
	for node in _made:
		if is_instance_valid(node): node.queue_free()
	_made.clear()
	slides.clear()
	seats.clear()
	fountains.clear()
	pitches.clear()


func _world():
	return _manager.plugin(World.ID) if _manager else null


## Collect the park parts from the place details' markers. Benches, sprays and balls are made once.
func build(spots: Array) -> void:
	_clear()
	var found := {}
	for part: Dictionary in spots:
		if not is_instance_valid(part.get("node")): continue
		var node: Node3D = part.node
		match part.kind:
			"slide", "slidetop", "slidefoot":
				var slide: Dictionary = found.get_or_add(part.id, {"id": part.id})
				slide[{"slide": "ladder", "slidetop": "top", "slidefoot": "foot"}[part.kind]] = node
			"swing": seats.append({"kind": "swing", "id": part.id, "node": node})
			"bench":
				seats.append({"kind": "bench", "id": part.id, "node": node})
				_keep(node, "ParkBench", bench_model)
			"fountain":
				fountains.append({"id": part.id, "node": node, "spray": _keep(node, "ParkSpray", spray)})
			"ball":
				var pitch: Dictionary = _pitch(part.id)
				pitch.kickoff = node
			"goal":
				var cut: int = String(part.id).rfind("_")
				if cut <= 0: continue
				_pitch(part.id.left(cut)).goals.append({"id": part.id, "node": node, "front": true})
	for slide: Dictionary in found.values():
		if slide.has("ladder") and slide.has("top") and slide.has("foot"): slides.append(slide)
	for id: String in pitches.keys():
		var pitch: Dictionary = pitches[id]
		if not pitch.has("kickoff") or pitch.goals.is_empty():
			pitches.erase(id)
			continue
		pitch.goals.sort_custom(func(a, b): return String(a.id) < String(b.id))
		for goal: Dictionary in pitch.goals: scores.get_or_add(goal.id, 0)
		var home: Node3D = pitch.kickoff
		pitch.ball = _keep(home, "ParkBall", ball_model)
		pitch.board = _keep(home, "ParkScore", score_board)
		pitch.vel = Vector3.ZERO
		pitch.wait = 0.
		pitch.why = ""
		if pitch.ball.has_meta("placed"): pitch.pos = pitch.ball.global_position
		else: _respawn(pitch, false)
		_show_score(pitch)


func _pitch(id: String) -> Dictionary:
	if not pitches.has(id): pitches[id] = {"id": id, "goals": []}
	return pitches[id]


# Reuse what an earlier scan made under this marker, or make it now.
func _keep(marker: Node3D, name_: String, make: Callable) -> Node3D:
	var have := marker.get_node_or_null(name_) as Node3D
	if not have:
		have = make.call()
		have.name = name_
		marker.add_child(have)
	_made.append(have)
	return have


func _process(delta: float) -> void:
	if not _app or not _app.stage: return
	var world = _world()
	var stage = _app.stage
	var key: String = (world._scan_key + "|%d" % world.spots.size()) if world else ""
	if key != _seen:
		_seen = key
		_stand()
		build(world.spots if world else [])
	_use_step(delta)
	for pitch: Dictionary in pitches.values(): _ball_step(pitch, delta)
	# The place details write the banner first; only fill it when they have nothing to say.
	var hint: String = stage.driving.hint
	if hint == _hint: hint = ""
	var mine := ""
	if not using.is_empty(): mine = "E · Get off" if using.kind == "seat" else ""
	elif hint.is_empty() and not stage.driving.active and (not world or world.using.is_empty()):
		mine = nearest().get("label", "")
	if mine or stage.driving.hint == _hint:
		stage.driving.hint = mine if mine else hint
	_hint = mine


## The park thing within reach of the player, with its banner label, or {}.
func nearest() -> Dictionary:
	var stage = _app.stage
	if not stage.player.visible or stage.driving.active: return {}
	var at: Vector3 = stage.player.global_position
	# Lambdas copy plain locals, so the pick lives in a dictionary.
	var pick := {"best": {}, "score": INF}
	var consider := func(what: Dictionary, point: Vector3, reach: float, bias := 0.) -> void:
		var d := Vector2(point.x - at.x, point.z - at.z).length()
		if d < reach and absf(point.y - at.y) < 2.2 and d + bias < pick.score:
			pick.score = d + bias
			pick.best = what
	for slide in slides:
		if is_instance_valid(slide.ladder):
			consider.call({"kind": "slide", "item": slide, "label": "E · Go down the slide"}, slide.ladder.global_position, REACH)
	for seat in seats:
		if is_instance_valid(seat.node):
			# A swing seat moves; reach for it a little further.
			consider.call({"kind": "seat", "item": seat, "label": "E · Sit on the " + seat.kind}, seat.node.global_position,
				REACH + (.4 if seat.kind == "swing" else 0.))
	for pitch: Dictionary in pitches.values():
		if pitch.wait <= 0. and is_instance_valid(pitch.ball):
			consider.call({"kind": "ball", "item": pitch, "label": "E · Kick the ball"}, pitch.pos, BALL_REACH)
	for fountain in fountains:
		if is_instance_valid(fountain.node):
			consider.call({"kind": "fountain", "item": fountain, "label": "E · Splash in the fountain"},
				fountain.node.global_position, FOUNTAIN_REACH, 2.)
	return pick.best


func _key(event: InputEventKey) -> bool:
	if event.echo or event.ctrl_pressed or event.alt_pressed or event.meta_pressed or event.keycode != KEY_E: return false
	var piano = _manager.plugin("puffin.atrium_piano")
	if piano and piano.playing: return false
	if not using.is_empty():
		# A slide finishes by itself; E gets off a swing or bench.
		if using.kind == "seat": _stand()
		return true
	if _app.stage.driving.active: return false
	var world = _world()
	if world and (not world.using.is_empty() or not world.nearest_spot().is_empty()): return false
	var near := nearest()
	if near.is_empty(): return false
	use(near)
	return true


## Use what nearest() found.
func use(near: Dictionary) -> void:
	match near.kind:
		"slide": _begin({"kind": "slide", "slide": near.item})
		"seat": _begin({"kind": "seat", "seat": near.item})
		"ball": kick(near.item)
		"fountain": splash(near.item)


func _begin(what: Dictionary) -> void:
	var stage = _app.stage
	stage.footpath.cancel()
	stage.velocity = Vector2.ZERO
	what.elapsed = 0.
	what.from = stage.player.global_transform
	what.cheered = false
	what.spot = _app.db.player
	using = what
	stage.player_action = "sit" if what.kind == "seat" else ""


# Where the player's origin goes to sit on `surface` facing along `basis`'s +Z.
func _sit_at(surface: Vector3, basis: Basis) -> Transform3D:
	var player = _app.stage.player
	var offset: Vector3 = player.seat_offset(Vector3.ZERO) if player.has_method("seat_offset") else Vector3(0., -.46, 0.)
	var frame := Transform3D(basis.orthonormalized(), surface)
	return Transform3D(frame.basis, frame * offset)


func _seat_frame(seat: Dictionary) -> Transform3D:
	var node: Node3D = seat.node
	if seat.kind == "bench":
		return _sit_at(node.global_position + Vector3.UP * BENCH_HEIGHT, Basis(Vector3.UP, node.global_rotation.y))
	return _sit_at(node.global_position, node.global_basis)


func _use_step(dt: float) -> void:
	if using.is_empty(): return
	var stage = _app.stage
	if stage.driving.active or _app.mode not in ["", null]:
		_stand()
		return
	using.elapsed += dt
	var player: Node3D = stage.player
	var from: Transform3D = using.from
	match using.kind:
		"seat":
			# Gone, or the game moved the player away (a map jump, a respawn): get up.
			if not is_instance_valid(using.seat.node) or _app.db.player.distance_to(using.spot) > 1.5:
				_stand()
				return
			var target := _seat_frame(using.seat)
			var t := smoothstep(0., 1., minf(1., using.elapsed * 2.2))
			player.global_transform = Transform3D(Basis(from.basis.orthonormalized().get_rotation_quaternion().slerp(
				target.basis.get_rotation_quaternion(), t)), from.origin.lerp(target.origin, t))
			stage.player_action = "sit"
		"slide": _slide_step(player)


# Climb the ladder, sit at the top, whoosh down the chute and hop off at the bottom.
func _slide_step(player: Node3D) -> void:
	var slide: Dictionary = using.slide
	if not (is_instance_valid(slide.ladder) and is_instance_valid(slide.top) and is_instance_valid(slide.foot)):
		_stand()
		return
	var stage = _app.stage
	var ladder: Vector3 = slide.ladder.global_position
	var top: Vector3 = slide.top.global_position
	var foot: Vector3 = slide.foot.global_position
	var facing := Basis(Vector3.UP, slide.top.global_rotation.y)
	var e: float = using.elapsed
	var from: Transform3D = using.from
	if e < CLIMB_TIME:
		# Step to the ladder, go up it, then step onto the platform behind the chute.
		var deck := Vector3(top.x, top.y + .04, top.z) + facing.z * -.45
		var high := Vector3(ladder.x, deck.y, ladder.z)
		var u := e / CLIMB_TIME
		var at: Vector3
		if u < .2: at = from.origin.lerp(Vector3(ladder.x, from.origin.y, ladder.z), smoothstep(0., .2, u))
		elif u < .75: at = Vector3(ladder.x, from.origin.y, ladder.z).lerp(high, smoothstep(.2, .75, u))
		else: at = high.lerp(deck, smoothstep(.75, 1., u))
		player.global_transform = Transform3D(facing, at)
		stage.player_action = ""
		return
	stage.player_action = "sit"
	if e < CLIMB_TIME + PERCH_TIME:
		var u := smoothstep(0., 1., (e - CLIMB_TIME) / PERCH_TIME)
		var sit := _sit_at(top, facing)
		var deck := Vector3(top.x, top.y + .04, top.z) + facing.z * -.45
		player.global_transform = Transform3D(facing, deck.lerp(sit.origin, u))
		return
	var s := (e - CLIMB_TIME - PERCH_TIME) / SLIDE_TIME
	if not using.cheered:
		using.cheered = true
		play("wheee")
	if s < 1.:
		# Speed up down the chute.
		var along := top.lerp(foot, pow(s, 1.7))
		player.global_transform = _sit_at(along, facing)
		return
	slid += 1
	var landing := foot + facing.z * .75
	_stand(Vector2(landing.x, landing.z), facing.z)


## Get up. A slide lands you at its foot; a seat puts you back where you walked up from.
func _stand(landing := Vector2.INF, look := Vector3.ZERO) -> void:
	if using.is_empty(): return
	using = {}
	if not _app or not _app.stage: return
	var stage = _app.stage
	var db = _app.db
	stage.player_action = ""
	if landing.is_finite() and db.native.can_stand(db.area, landing, stage.RADIUS):
		db.player = landing
		if look: db.heading = atan2(look.x, look.z)
	stage.player.rotation = Vector3(0., db.heading, 0.)
	stage.player.position = Vector3(db.player.x, stage.altitude(db.player), db.player.y)


## Kick the ball toward the goal in front of the player, or straight ahead.
func kick(pitch: Dictionary) -> void:
	var player: Node3D = _app.stage.player
	var ahead := Vector3(player.global_basis.z.x, 0., player.global_basis.z.z).normalized()
	var to_ball: Vector3 = pitch.pos - player.global_position
	to_ball.y = 0.
	if to_ball.length() > .1 and ahead.dot(to_ball.normalized()) < .2: ahead = to_ball.normalized()
	var aim := ahead
	var best := deg_to_rad(42.)
	for goal: Dictionary in pitch.goals:
		var mouth: Vector3 = goal.node.global_position - pitch.pos
		mouth.y = 0.
		if mouth.length() > 22.: continue
		var angle := ahead.angle_to(mouth.normalized())
		if angle < best:
			best = angle
			aim = mouth.normalized()
	pitch.vel = aim * KICK + Vector3.UP * 2.1
	kicks += 1
	if player.has_method("gesture"): player.gesture("tap", pitch.pos)
	_play_ball("kick")


# The ball rolls, bounces and is dribbled by walking into it; goals and leaving the pitch respawn it.
func _ball_step(pitch: Dictionary, dt: float) -> void:
	if not is_instance_valid(pitch.get("ball")) or not is_instance_valid(pitch.get("kickoff")): return
	var stage = _app.stage
	var ball: Node3D = pitch.ball
	if pitch.wait > 0.:
		pitch.wait -= dt
		if pitch.wait <= 0.: _respawn(pitch)
	var p: Vector3 = pitch.pos
	var v: Vector3 = pitch.vel
	var me: Vector3 = stage.player.global_position
	if pitch.wait <= 0. and using.is_empty() and stage.player.visible and not stage.driving.active:
		var gap := Vector2(p.x - me.x, p.z - me.z)
		var walk: Vector2 = stage.velocity
		if gap.length() < .5 and walk.length() > .3 and walk.normalized().dot(gap.normalized()) > -.2:
			var push := gap.normalized() * (walk.length() * 1.3 + .6)
			if Vector2(v.x, v.z).dot(gap.normalized()) < push.length():
				v.x = push.x
				v.z = push.y
	v.y -= GRAVITY * dt
	p += v * dt
	var floor_y: float = stage.altitude(Vector2(p.x, p.z)) + BALL_RADIUS
	if p.y <= floor_y:
		p.y = floor_y
		v.y = -v.y * .45 if v.y < -1.2 else 0.
		var keep := exp(-1.2 * dt)
		v.x *= keep
		v.z *= keep
		if Vector2(v.x, v.z).length() < .05:
			v.x = 0.
			v.z = 0.
	var flat := Vector3(v.x, 0., v.z)
	if flat.length() > .01:
		ball.global_basis = Basis(Vector3.UP.cross(flat.normalized()), flat.length() * dt / BALL_RADIUS) * ball.global_basis.orthonormalized()
	for goal: Dictionary in pitch.goals:
		var node: Node3D = goal.node
		var local := Transform3D(node.global_basis.orthonormalized(), node.global_position).affine_inverse() * p
		var inside := absf(local.x) < GOAL_HALF and local.y < GOAL_HIGH
		if goal.front and local.z < 0. and inside and pitch.wait <= 0.: _score(pitch, goal)
		# The net catches a goal.
		if inside and local.z < -NET_DEPTH and pitch.why == "goal":
			v = Vector3(0., minf(v.y, 0.), 0.)
		goal.front = local.z >= 0.
	var home: Vector3 = pitch.kickoff.global_position
	if pitch.wait <= 0. and Vector2(p.x - home.x, p.z - home.z).length() > OUT:
		pitch.wait = OUT_TIME
		pitch.why = "out"
	pitch.pos = p
	pitch.vel = v
	ball.global_position = p
	ball.set_meta("placed", true)


func _score(pitch: Dictionary, goal: Dictionary) -> void:
	scores[goal.id] = int(scores.get(goal.id, 0)) + 1
	goals += 1
	pitch.wait = RESPAWN
	pitch.why = "goal"
	pitch.vel *= .35
	_show_score(pitch, true)
	_play_ball("goal")
	var player = _app.stage.player
	if player.has_method("gesture"): player.gesture("joy")
	if _app.has_method("toast"): _app.toast(L10n.text("Goal!  %s") % score_text(pitch), "help")


func score_text(pitch: Dictionary) -> String:
	var list: Array = pitch.goals
	if list.size() < 2: return str(scores.get(list[0].id, 0))
	# Each side's score is the goals put into the other side's net.
	return "%d – %d" % [scores.get(list[1].id, 0), scores.get(list[0].id, 0)]


func _show_score(pitch: Dictionary, goal := false) -> void:
	var board := pitch.get("board") as Label3D
	if board: board.text = ("GOAL!\n" if goal else "") + score_text(pitch)


func _respawn(pitch: Dictionary, sound := true) -> void:
	var home: Node3D = pitch.kickoff
	pitch.pos = home.global_position + Vector3.UP * (BALL_RADIUS + .5)
	pitch.vel = Vector3.ZERO
	pitch.wait = 0.
	pitch.why = ""
	for goal: Dictionary in pitch.goals: goal.front = true
	if is_instance_valid(pitch.get("ball")): pitch.ball.global_position = pitch.pos
	_show_score(pitch)
	if sound:
		respawns += 1
		_play_ball("pop")


func splash(fountain: Dictionary) -> void:
	splashes += 1
	var player = _app.stage.player
	var centre: Vector3 = fountain.node.global_position
	if player.has_method("set_interest"): player.set_interest(centre + Vector3.UP)
	if player.has_method("gesture"): player.gesture("joy")
	var burst := fountain.spray.get_node_or_null("Burst") as CPUParticles3D
	if burst: burst.restart()
	play("splash")


func play(kind: String) -> void:
	last_sound = kind
	if _voice:
		_voice.stream = Sounds.stream(kind)
		_voice.play()


func _play_ball(kind: String) -> void:
	last_sound = kind
	if _ball_voice:
		_ball_voice.stream = Sounds.stream(kind)
		_ball_voice.play()


static func _paint(colour: Color, rough := .8) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = colour
	paint.roughness = rough
	return paint


static func _box(parent: Node3D, size: Vector3, at: Vector3, paint: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = paint
	mesh.position = at
	parent.add_child(mesh)
	return mesh


## A park bench in the Atrium's colours: wooden slats on dark iron legs, facing +Z.
static func bench_model() -> Node3D:
	var bench := Node3D.new()
	var wood := _paint(Color("98633b"))
	var iron := _paint(Color("203b47"), .5)
	for i in 3: _box(bench, Vector3(1.6, .04, .13), Vector3(0., BENCH_HEIGHT - .02, -.15 + i * .15), wood)
	for i in 2:
		var back := _box(bench, Vector3(1.6, .11, .035), Vector3(0., .62 + i * .16, -.27), wood)
		back.rotation.x = -.18
	for side in [-.68, .68]:
		_box(bench, Vector3(.05, BENCH_HEIGHT - .04, .05), Vector3(side, (BENCH_HEIGHT - .04) / 2., .14), iron)
		_box(bench, Vector3(.05, .86, .05), Vector3(side, .43, -.25), iron)
		_box(bench, Vector3(.05, .04, .5), Vector3(side, BENCH_HEIGHT - .06, -.05), iron)
	return bench


## A fountain's jet: a steady upward spray and a burst for splashing.
static func spray() -> Node3D:
	var holder := Node3D.new()
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(.62, .88, 1., .8)
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.emission_enabled = true
	water.emission = Color("7fd8ff")
	water.emission_energy_multiplier = .4
	var drop := SphereMesh.new()
	drop.radius = .07
	drop.height = .14
	drop.radial_segments = 6
	drop.rings = 3
	drop.material = water
	for name_: String in ["Jet", "Burst"]:
		var jet := CPUParticles3D.new()
		jet.name = name_
		jet.mesh = drop
		jet.direction = Vector3.UP
		jet.gravity = Vector3(0., -GRAVITY, 0.)
		if name_ == "Jet":
			jet.position = Vector3.UP * 2.2
			jet.amount = 110
			jet.lifetime = 1.1
			jet.spread = 22.
			jet.initial_velocity_min = 1.6
			jet.initial_velocity_max = 2.4
		else:
			jet.position = Vector3.UP * .6
			jet.amount = 90
			jet.lifetime = .9
			jet.one_shot = true
			jet.explosiveness = .9
			jet.emitting = false
			jet.spread = 60.
			jet.initial_velocity_min = 2.5
			jet.initial_velocity_max = 4.
			jet.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			jet.emission_sphere_radius = 2.
		holder.add_child(jet)
	return holder


## A white football with dark patches.
static func ball_model() -> Node3D:
	var ball := Node3D.new()
	ball.top_level = true
	var shell := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = BALL_RADIUS
	sphere.height = BALL_RADIUS * 2.
	shell.mesh = sphere
	shell.material_override = _paint(Color("fbfaf3"), .55)
	ball.add_child(shell)
	var patch := SphereMesh.new()
	patch.radius = BALL_RADIUS * .34
	patch.height = BALL_RADIUS * .2
	var dark := _paint(Color("1f2a30"), .6)
	for direction: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK,
			Vector3(1, 1, 1).normalized(), Vector3(-1, -1, 1).normalized()]:
		var spot := MeshInstance3D.new()
		spot.mesh = patch
		spot.material_override = dark
		var side := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > .9 else Vector3.UP
		spot.transform = Transform3D(Basis.looking_at(direction, side) * Basis(Vector3.RIGHT, PI / 2.), direction * BALL_RADIUS * .93)
		ball.add_child(spot)
	return ball


## The score, floating above the kick-off spot.
static func score_board() -> Node3D:
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3.UP * 3.4
	label.font_size = 96
	label.pixel_size = .006
	label.outline_size = 22
	label.modulate = Color("fff6dc")
	label.outline_modulate = Color("203d4a")
	label.no_depth_test = false
	return label
