extends RefCounted
## Pip's working gestures. The visitor controller owns locomotion, timing
## and the actual task. This class only reacts to the visible activity.
const Kit := preload("res://world/people/field_kit.gd")
const Umbrella := preload("res://world/people/attention_umbrella.gd")
const Balloons := preload("res://world/people/attention_balloons.gd")
const Fairy := preload("res://world/people/attention_fairy.gd")
const Knock := preload("res://world/people/attention_knock.gd")
const ACTIONS := {
	"search": "lens", "read": "folder", "carry": "folder",
	"command": "terminal", "web": "terminal", "tool": "terminal",
	"edit": "work", "reply": "work", "plan": "work",
	"think": "thinking", "question": "wave", "done": "joy",
	"rummage": "folder", "browse": "cast", "confirm": "check",
	"attention_still": "", "rain_umbrella": "", "startled_run": "", "screen_knock": "", "fairy_bottle": "", "balloon_attention": ""
}
const PROPS := ["lens", "folder", "terminal", "cast", "check"]
const PALM_ACTIVITIES := ["rain_umbrella", "balloon_attention", "fairy_bottle", "screen_knock"]
var projection := .0
var place_chair := .0
var gesture := Vector4.ZERO
var lead := 1
var kit: Kit
var umbrella: Umbrella
var balloons: Balloons
var lift := .0
var dangle := .0
var crouch := .0
var knock: Knock
var fairy: Fairy
var gear := ""
var requested := ""
var elapsed := .0
var palms: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var amount := Vector2.ZERO
var _mount := Transform3D.IDENTITY
var _clock := .0
var _keystroke := .0
var _lift := .0
var _read := .0
var _look := Vector3.ZERO
var _body := Vector3.ZERO
var _weight := .0
var _engaged := .0


static func prepare_props() -> void:
	if Kit._meshes.is_empty(): Kit.new().free()


func start(activity: String, socket: Node3D) -> void:
	requested = ACTIONS.get(activity, "")
	elapsed = .0
	if activity == "rain_umbrella":
		if not umbrella:
			umbrella = Umbrella.new()
			socket.get_parent().add_child(umbrella)
		umbrella.begin()
	elif umbrella:
		umbrella.hide()
	if activity == "balloon_attention":
		if not balloons:
			balloons = Balloons.new()
			socket.get_parent().add_child(balloons)
		balloons.begin()
	elif balloons:
		balloons.hide()
	if activity == "screen_knock":
		if not knock:
			knock = Knock.new()
			socket.get_parent().add_child(knock)
		knock.begin()
	elif knock:
		knock.hide()
	if activity == "fairy_bottle":
		if not fairy:
			fairy = Fairy.new()
			socket.get_parent().add_child(fairy)
		fairy.begin()
	elif fairy:
		fairy.hide()
	if not kit and requested in PROPS:
		kit = Kit.new()
		socket.add_child(kit)


func advance(activity: String, fallback: String, dt: float) -> String:
	elapsed += dt
	_clock += dt
	_keystroke += dt * (4.16 if activity == "web" else 5.77)
	var next := requested if requested in PROPS else ""
	if gear=="check":
		kit.animate_keys(dt)
		if kit.spring>0.: next = "check"
	# Fold away one prop before taking out another. A burst of events can
	# reverse the same movement without allocating nodes or restarting clips.
	if gear != next:
		_lift = maxf(.0, _lift - dt * 5.8)
		if _lift <= .0:
			gear = next
			if kit:
				kit.lens.visible = gear == "lens"
				kit.folder.visible = gear == "folder"
				kit.terminal.visible = gear == "terminal"
				kit.check.visible = gear == "check"
			if gear:
				_clock = .0
	if gear and gear == next:
		_lift = minf(1., _lift + dt * 3.75)
	_read = lerpf(float(activity == "read"), _read, exp(-dt * 9.))
	_weight = smoothstep(.0, .858, _lift)
	amount = Vector2.ZERO
	lift = .0
	dangle = .0
	crouch = .0
	if gear:
		return ""
	if activity == "fairy_bottle":
		fairy.advance(dt)
		crouch = fairy.crouch
	if activity == "balloon_attention":
		balloons.advance(dt)
		lift = balloons.lift
		dangle = smoothstep(.02, .37, lift)
		crouch = .107 * balloons.crouch()
	if activity == "rain_umbrella":
		umbrella.advance(dt)
		lift = umbrella.jump
		dangle = smoothstep(.0, .17, lift)
		crouch = umbrella.crouch
	if activity == "screen_knock":
		var motion := Knock.motion(elapsed)
		crouch = .035 * motion.x * (1. - motion.y)
	if not activity:
		return fallback
	if activity == "question":
		# Two waves, a pause to listen and a gentle reminder.
		return "wave" if fposmod(elapsed, 3.48) < 1.57 else ""
	if activity == "done":
		return "joy" if elapsed < .84 else ""
	return requested


func scribe_rate(activity: String) -> float:
	match activity:
		"plan": return .68
		"edit": return 1.32
		_: return 1.


func _wave(hand: int, time: float, weight: float) -> void:
	var sign_x := Knock.side(hand)
	var angle := time * 10.4 + .65 * sin(2.71 * time)
	var reach := sin(angle)
	# Reach out on the downswing, then bring the paw back beside the cheek.
	palms[hand] = Vector3(sign_x * (.49 + .141 * reach),
		.609 + .072 * cos(angle + .32) - .091 * reach, .152 + .045 * sin(angle - .52))
	amount[hand] = weight


func _pilot(body: Node3D, rabbit: bool) -> void:
	var lift_paw := smoothstep(.30, .80, elapsed)
	var buckle := smoothstep(.77, 1.12, elapsed)
	var stow := smoothstep(.0, Balloons.STOW_TIME, balloons.time) if balloons.phase == Balloons.Phase.STOW else .0
	var free := 1 - Balloons.TORCH_HAND
	palms[free] = Vector3(.34, -.024, .26).lerp(Vector3(.52, .46, .18), lift_paw)
	var strap := Vector3(.37, .373, .14) if rabbit else Vector3(.22, .431, -.16)
	palms[free] = palms[free].lerp(strap, buckle)
	amount[free] = smoothstep(.0, .29, elapsed) * (1. - smoothstep(.99, 1.37, elapsed))
	var raise := smoothstep(.58, 1.32, elapsed) * (1. - stow)
	palms[Balloons.TORCH_HAND] = Vector3(-.31, .042, .08).lerp(Vector3(-.47, .49, .31), raise)
	amount[Balloons.TORCH_HAND] = smoothstep(.28, .62, elapsed) * (1. - stow)
	var wave := dangle
	if balloons.phase == Balloons.Phase.DESCEND:
		wave *= 1. - smoothstep(.0, .38, balloons.time)
	if wave > .0: _wave(free, elapsed, wave)
	body.rotation += Vector3(.29 * balloons.crouch() - .056 * dangle, -.14 * (1. - lift_paw),
		-.122 * balloons.crouch() + .047 * sin(elapsed * 2.1) * dangle)


func _shelter(body: Node3D) -> void:
	var hand := umbrella.hand
	var other := 1 - hand
	var side := Umbrella.side(hand)
	var windup := smoothstep(1.59, 2.01, umbrella.age) * (1. - umbrella.toss)
	var recoil := umbrella.fear * sin(24. * umbrella.age) * .048
	palms[hand] = Vector3(side * (.35 + .142 * umbrella.raise + .11 * umbrella.toss - .155 * windup),
		.012 + .388 * umbrella.raise + .093 * umbrella.fear - .13 * umbrella.toss + recoil,
		.076 + .127 * umbrella.raise + .172 * windup)
	amount[hand] = smoothstep(.0, .20, umbrella.time) * (1. - smoothstep(Umbrella.THROW, Umbrella.THROW + .34, umbrella.age))
	if umbrella.wave > .0: _wave(other, umbrella.time, umbrella.wave)
	if umbrella.fear > .0:
		palms[other] = Vector3(-side * (.50 + recoil), .621 - recoil, .17).lerp(
			Vector3(-side * .163, .45, .31), smoothstep(.58, 1.18, umbrella.age))
		amount[other] = umbrella.fear
	body.rotation += Vector3(.31 * (1. - umbrella.raise) - .21 * dangle + .095 * windup,
		side * (.28 * windup - .28 * umbrella.toss),
		side * (.12 * umbrella.fear - .14 * umbrella.toss + .043 * umbrella.wave * cos(8. * umbrella.time)))


func prepare(actor, body: Node3D, activity: String, hands_free := 1.) -> void:
	_body = Vector3.ZERO
	_engaged = hands_free * _weight * maxf(.0, 1. - actor._remote - actor._wave - actor._joy - actor._thinking)
	if activity == "fairy_bottle" and not gear:
		fairy.gesture(self, body)
	if activity == "rain_umbrella" and not gear:
		_shelter(body)
	if activity == "startled_run" and not gear:
		var flail := sin(14. * elapsed)
		for i in 2:
			var side := Knock.side(i)
			palms[i] = Vector3(side * (.48 + .083 * flail * side), .52 - .135 * side * flail, .12)
		amount = Vector2.ONE * smoothstep(.0, .16, elapsed)
		body.rotation.z += .093 * flail
	if activity == "balloon_attention" and not gear:
		_pilot(body, actor.kind == "rabbit")
	if activity == "attention_still" and not gear:
		palms[1] = Vector3(.48, .54, .17)
		amount[1] = smoothstep(.0, .25, elapsed) if actor.kind == "rabbit" else 1.
	if activity == "screen_knock" and not gear:
		var motion := Knock.motion(elapsed)
		var side := Knock.side(knock.hand)
		palms[knock.hand] = Vector3(side * (.499 + .012 * motion.y), .418 + .072 * motion.y,
			.169 + .261 * motion.y)
		amount[knock.hand] = motion.x
		body.rotation.x += .055 * motion.x + .113 * motion.y
		body.rotation.z += side * (.076 * motion.x - .049 * motion.y)
		# Cup the free paw to listen in the pause between triplets.
		var beat := fposmod(elapsed, Knock.PERIOD)
		palms[1 - knock.hand] = Vector3(-side * .41, .498, .177)
		amount[1 - knock.hand] = smoothstep(1.24, 1.75, beat) * (1. - smoothstep(2.47, 2.94, beat))
	if not gear: return
	var gait = actor._gait
	var run: float = gait.run
	match gear:
		"lens": _scan(run)
		"folder":
			if activity == "rummage": _rummage()
			else: _files(run, gait.bounce)
		"terminal": _type(run)
		"cast": _cast()
		"check":
			var up: float = .018*sin(_clock*3.4) + .017*gait.bounce
			var push := kit.recoil
			_body = Vector3(-.05-.035*push,.0,.0)
			_look = Vector3(-.078+.12*push,.065*sin(3.*_clock),.047)
			_mount = Transform3D(Basis(Vector3.RIGHT,-.53+.055*push),Vector3(.0,.123+up-.024*push,.325-.041*push))
			palms[0] = _mount * Vector3(-Kit.PAW_X,-.055,-.064)
			palms[1] = _mount * Vector3(Kit.PAW_X,-.055,-.064)
	amount = Vector2(.0 if gear == "lens" else _engaged, _engaged)
	if gear == "check" and kit.review_only: amount.y = .0
	body.rotation += _body * _engaged


func _rummage() -> void:
	# Lean over the rim, thumb the dividers apart and pull a sheet up.
	var pull := smoothstep(.27,1.14,elapsed)
	var file := .5-.5*cos(8.6*elapsed)
	var tilt := sin(elapsed*5.2)
	_body = Vector3(.42-.24*pull+.039*file,.16*tilt,-.051*file)
	_look = Vector3(.34-.11*pull,.21*tilt,-.073)
	_mount = Transform3D(Basis.from_euler(Vector3(.34+.23*pull,.038,tilt*.112)),
		Vector3(.063*tilt,-.024+.17*pull,.433-.111*pull))
	kit.sheet.position = Vector3(.032*tilt,.017+.114*file,.017)
	kit.sheet.rotation.z = -.13*tilt
	palms[0] = _mount * Vector3(-.221,-.031,.0)
	palms[1] = _mount * Vector3(.191,.114*file,-.039)


func _cast() -> void:
	# The lead paw sweeps and taps. The other joins it to spread the image.
	# Use the same contact envelope as the light on the glass.
	var sweep := sin(PI*projection)
	var turn := sin(PI*place_chair)
	var side := 1. if lead else -1.
	var reach := gesture.z * projection
	var open := gesture.w * projection
	var aim := Vector2(gesture.x,gesture.y) * reach
	_body = Vector3(.28*(1.-projection)+-.042+.068*reach,.53*turn+side*(.18*sweep+.18*reach)-.35*aim.x,-.22*turn+.11*aim.x)
	_look = Vector3(.22-.31*projection+.24*turn+.33*aim.y,.34*aim.x+.45*turn,-.04*sweep)
	var rest := Vector3(.237*side,.027+.029*projection,.204)
	var swipe := Vector3(.244*side+.399*gesture.x,.352-.83*gesture.y,.35)
	palms[lead] = rest.lerp(swipe,reach)+Vector3(.18*side,.551,.072)*sweep
	palms[1-lead] = Vector3(-rest.x,.046,.267).lerp(Vector3(-swipe.x,swipe.y-.034,.361),open)
	palms[1] = palms[1].lerp(Vector3(.36+.17*turn,.054+.088*place_chair,.28-.24*turn),smoothstep(.0,.32,place_chair))

func _scan(run: float) -> void:
	# Alternate broad sweeps and little adjustments of focus. Keep the
	# wrist below the eye and let the torso turn with the instrument.
	var sweep := sin(_clock * 2.27 + .43 * sin(_clock * 4.41))
	var tilt := sin(_clock * 3.34 + .39)
	var up := .008 * tilt - .014 * run
	_body = Vector3(.031 + .03 * tilt, .196 * sweep, -.055 * sweep)
	_look = Vector3(.137 + .025 * tilt, .124 * sweep, -.086 + .046 * tilt)
	palms[1] = Vector3(.305 + .024 * sweep, .407 + up, .335 - .007 * sweep)
	_mount = Transform3D(Basis.from_euler(Vector3(.318, .074 * sweep, .31 - .022 * sweep)), palms[1])


func _files(run: float, bounce: float) -> void:
	# Lift the top page independently while Pip follows a line, then slide
	# it behind the folder's front flap. In transit, hug the folder closer.
	var sway := sin(2.46 * _clock)
	var leaf := _read * smoothstep(-.54, .52, sin(2.83 * _clock - .76))
	var raise := .035 * run + .007 * bounce
	var pick := sin(PI * _lift)
	var track := .5 - .5 * cos(4.63 * _clock)
	_body = Vector3(.132 * pick, -.049 + .021 * sway, -.024 * _read)
	_look = Vector3(.059 + .22 * _read + .051 * leaf, -.12 * _read * (track - .49), .039 + .043 * sway)
	_mount = Transform3D(Basis.from_euler(Vector3(.091 + .256 * _read, -.026, .053 + .024 * sway)),
		Vector3(-.004, .153 + raise - .046 * pick + .028 * _read, .315 + .027 * _read))
	kit.sheet.position = Vector3(.005 + .019 * leaf, .028 + .077 * leaf, .017)
	kit.sheet.rotation.z = -.041 - .058 * leaf
	palms[0] = _mount * Vector3(-.231, -.02, -.017)
	palms[1] = _mount * Vector3(.232 - .018 * _read, -.01 + .084 * leaf, -.027)


func _type(run: float) -> void:
	# Support a small clamshell under its left edge. Tap two rows of keys
	# in short bursts. The moving caret shares the same clock as the paw.
	var phase := _keystroke
	var key := floori(phase)
	var t := fposmod(phase, 1.)
	var hop := smoothstep(.21, .86, t)
	var pressed := smoothstep(-.65, .02, sin(_clock * 3.66)) * (1. - .57 * run)
	var depth := pressed * (.5 + .5 * cos(TAU * t))
	var next := key + 1
	var col := lerpf(posmod(key * 2, 3), posmod(next * 2, 3), hop)
	var row := lerpf(key % 2, next % 2, hop)
	var read := 1. - pressed
	_body = Vector3(.039 + .014 * depth, .024 * sin(1.72 * _clock), -.03)
	_look = Vector3(.252 - .111 * read + .013 * depth, .026 + .044 * sin(_clock * 1.84), .041 * read)
	_mount = Transform3D(Basis.from_euler(Vector3(.102, -.033, -.044)),
		Vector3(.0, .126 + .046 * run + .006 * sin(3.1 * _clock), .356))
	kit.lid.rotation.x = .51 + .032 * sin(_clock * 2.71) + (1. - _weight) * .55
	kit.cursor.position = Vector3(.098 + .013 * posmod(key, 5), .059, -.033)
	palms[0] = _mount * Vector3(-.173, -.076, -.084)
	palms[1] = _mount * Vector3(.075 + .049 * col, .156 - .037 * depth, -.012 - .032 * row)


func face(actor, head: Node3D, activity: String) -> float:
	if gear:
		head.rotation = head.rotation.lerp(_look, _engaged)
		# Follow the line of text or the sweep of the lens. Keep the eyes
		# on the curved cheek and preserve natural blinks.
		var down := -.005 if gear != "lens" else .0
		var across := clampf(.093 * _look.y, -.006, .006)
		for i in 2:
			var side = actor._rig_sides[i]
			var eye: Node3D = side.eye
			var look := Vector3(across, down, (.34 if i == 0 else -.34) * across)
			eye.position = eye.position.lerp(side.eye_rest + look, _engaged)
			side.lid.position = eye.position
		if gear == "lens":
			var focus := _engaged * smoothstep(-.61, .82, sin(_clock * 3.34 + .39))
			actor._part.EyeL.scale.y *= 1. - .29 * focus
			actor._part.LashL.scale.y = actor._part.EyeL.scale.y
			actor._part.BrowL.rotation.z -= .134 * focus
			actor._part.BrowR.position.y += .012 * focus
	elif activity == "fairy_bottle":
		head.rotation += fairy.gaze
		for side in actor._rig_sides:
			if side.brow: side.brow.position.y += fairy.brows
	elif activity == "rain_umbrella" or activity == "startled_run":
		var running := activity == "startled_run"
		var fright := 1. if running else umbrella.fear
		if not running:
			var side := Umbrella.side(umbrella.hand)
			var peek := smoothstep(.46, .81, umbrella.age) * (1. - smoothstep(1.87, 2.23, umbrella.age))
			head.rotation += Vector3(.24 * (1. - umbrella.raise) - .22 * peek, side * .53 * peek,
				side * (.114 * peek + .075 * sin(5.5 * elapsed) * umbrella.wave))
		for eye in actor._rig_sides:
			if not eye.brow: continue
			eye.brow.position.y += .046 * fright
			eye.eye.scale.y *= (1. + .25 * fright) * (1. - .92 * dangle)
			eye.lid.scale.y = eye.eye.scale.y
		return fright
	elif activity == "screen_knock":
		var side := Knock.side(knock.hand)
		head.rotation.z += side * .175 * amount[1 - knock.hand]
		head.rotation.x += .073 * Knock.motion(elapsed).y
		actor._part.BrowL.position.y += .023 * amount[1 - knock.hand]
	elif activity == "balloon_attention":
		head.rotation.x += .28 * balloons.crouch()
		head.rotation.z += .096 * sin(3.6 * elapsed) * dangle
		actor._part.BrowR.position.y += .019 * dangle
	elif activity == "question":
		var ask := smoothstep(.0, .32, elapsed) * (.47 + .53 * cos(3.6 * elapsed))
		head.rotation.z += .125 * ask
		actor._part.BrowL.position.y += .023 * ask
		actor._part.BrowR.position.y += .013 * ask
	return .0


func _activity_palm(actor, side: int) -> Vector3:
	if actor.kind == "rabbit" and actor._agent_surface:
		var fitted: Vector3 = actor._agent_surface.palm(side)
		if fitted.is_finite(): return fitted
	return actor._model.to_global(actor._palms[side])


func attach(actor, torso: Transform3D) -> void:
	if actor.assignment == "rain_umbrella" and not gear:
		var grip := _activity_palm(actor, umbrella.hand)
		umbrella.hold(actor.global_basis, grip, actor.head_center())
		return
	if actor.assignment == "balloon_attention" and not gear:
		var feet: Vector3 = actor.global_position + actor.attention_offset
		var model: Transform3D = actor._model.global_transform
		balloons.hold(actor.global_basis, feet, model * torso, _activity_palm(actor, Balloons.TORCH_HAND),
			_activity_palm(actor, 1 - Balloons.TORCH_HAND), elapsed)
		return
	if actor.assignment == "fairy_bottle" and not gear:
		fairy.hold(_activity_palm(actor, fairy.hand), _activity_palm(actor, 1 - fairy.hand))
		return
	if actor.assignment == "screen_knock" and not gear:
		var knuckles := _activity_palm(actor, knock.hand)
		knuckles += actor.global_basis.z * .079 + Vector3.UP * .029
		knock.strike(knuckles, elapsed)
		return
	if not gear or gear=="cast": return
	var draw := smoothstep(.51, 1., _lift) * smoothstep(.64, .866, _engaged)
	actor.hand_socket.visible = draw > .012
	if draw <= .012: return
	# Draw from the actual paw even as the elbow folds on the first beat.
	var i := 1 if gear == "lens" else 0
	var palm: Vector3 = actor._palms[i]
	if actor._agent_surface:
		var fitted: Vector3 = actor._agent_surface.palm(i)
		if fitted.is_finite(): palm = actor._model.to_local(fitted)
	var grip := torso.affine_inverse() * palm
	var at := _mount
	at.origin = grip + (_mount.origin - palms[i]) * draw
	actor.hand_socket.transform = actor._model.transform * torso * at.scaled_local(Vector3.ONE * draw)
