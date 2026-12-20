extends RefCounted
## Pip's working gestures. The visitor controller owns locomotion, timing
## and the actual task. This class only reacts to the visible activity.
const Kit := preload("res://people/field_kit.gd")
const Umbrella := preload("res://people/attention_umbrella.gd")
const Balloons := preload("res://people/attention_balloons.gd")
const Knock := preload("res://people/attention_knock.gd")
const ACTIONS := {
	"search": "lens", "read": "folder", "carry": "folder",
	"command": "terminal", "web": "terminal", "tool": "terminal",
	"edit": "work", "reply": "work", "plan": "work",
	"think": "thinking", "question": "wave", "done": "joy",
	"rummage": "folder", "browse": "cast", "confirm": "check",
	"attention_still": "", "rain_umbrella": "", "screen_knock": "", "balloon_attention": ""
}
const PROPS := ["lens", "folder", "terminal", "cast", "check"]
var projection := .0
var place_chair := .0
var gesture := Vector4.ZERO
var lead := 1
var kit: Kit
var umbrella: Umbrella
var balloons: Balloons
var balloon_target := Vector3.INF
var knock: Knock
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
	if gear:
		return ""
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


func prepare(actor, body: Node3D, activity: String) -> void:
	_body = Vector3.ZERO
	_engaged = _weight * maxf(.0, 1. - actor._remote - actor._wave - actor._joy - actor._thinking)
	if activity == "rain_umbrella" and not gear:
		var beat := .82 if umbrella.reduced_motion else fposmod(elapsed, Umbrella.PERIOD)
		var lift := smoothstep(.05, .52, beat)
		var toss := smoothstep(Umbrella.THROW - .24, Umbrella.THROW, beat) * (1. - smoothstep(Umbrella.THROW, Umbrella.THROW + .32, beat))
		var reach := smoothstep(4.39, 5.18, beat) * (1. - smoothstep(5.62, Umbrella.PERIOD, beat))
		var side := Umbrella.side(umbrella.hand)
		palms[umbrella.hand] = Vector3(side * (.52 + .15 * toss - .19 * reach),
			.245 + .13 * lift - .25 * reach, .30 + .09 * toss - .22 * reach)
		amount[umbrella.hand] = 1.
		body.rotation.z += side * (.10 * toss - .08 * reach)
	if activity == "balloon_attention" and not gear:
		var hand := balloons.hand
		var side := Knock.side(hand)
		palms[hand] = Vector3(side * .43, .423, .33)
		amount[hand] = smoothstep(.12, .59, elapsed)
		palms[1 - hand] = Vector3(-side * .11, .29, .17)
		amount[1 - hand] = smoothstep(.0, .13, elapsed) * (1. - smoothstep(.29, Balloons.TAKEOFF + .11, elapsed))
		body.rotation.z += .026 * sin(elapsed * 2.1)
	if activity == "attention_still" and not gear:
		palms[1] = Vector3(.48, .54, .17)
		amount[1] = 1.
	if activity == "screen_knock" and not gear:
		var motion := Knock.motion(elapsed)
		var side := Knock.side(knock.hand)
		palms[knock.hand] = Vector3(side * (.499 + .012 * motion.y), .418 + .072 * motion.y,
			.169 + .261 * motion.y)
		amount[knock.hand] = motion.x
		body.rotation.x += .071 * motion.x + .050 * motion.y
		body.rotation.z += side * .064 * motion.x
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


func face(actor, head: Node3D, activity: String) -> void:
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
		if gear == "lens":
			var focus := _engaged * smoothstep(-.61, .82, sin(_clock * 3.34 + .39))
			actor._part.EyeL.scale.y *= 1. - .29 * focus
			actor._part.BrowL.rotation.z -= .134 * focus
			actor._part.BrowR.position.y += .012 * focus
	elif activity == "question":
		var ask := smoothstep(.0, .32, elapsed) * (.47 + .53 * cos(3.6 * elapsed))
		head.rotation.z += .125 * ask
		actor._part.BrowL.position.y += .023 * ask
		actor._part.BrowR.position.y += .013 * ask


func attach(actor, torso: Transform3D) -> void:
	if actor.assignment == "rain_umbrella" and not gear:
		var grip: Vector3 = actor.to_global(actor._model.transform * actor._palms[umbrella.hand])
		umbrella.hold(actor.global_basis, grip, elapsed)
		return
	if actor.assignment == "balloon_attention" and not gear:
		var feet: Vector3 = actor.global_position + actor.attention_offset
		var grip: Vector3 = actor.to_global(actor._model.transform * actor._palms[balloons.hand])
		balloons.hold(actor.global_basis, feet, grip, elapsed, feet.distance_squared_to(balloon_target) < .16)
		return
	if actor.assignment == "screen_knock" and not gear:
		var knuckles: Vector3 = actor.to_global(actor._model.transform * actor._palms[knock.hand])
		knuckles += actor.global_basis.z * .079 + Vector3.UP * .029
		knock.strike(knuckles, elapsed)
		return
	if not gear or gear=="cast": return
	var draw := smoothstep(.51, 1., _lift) * smoothstep(.64, .866, _engaged)
	actor.hand_socket.visible = draw > .012
	if draw <= .012: return
	# Draw from the actual paw even as the elbow folds on the first beat.
	var i := 1 if gear == "lens" else 0
	var grip: Vector3 = torso.affine_inverse() * actor._palms[i]
	var at := _mount
	at.origin = grip + (_mount.origin - palms[i]) * draw
	actor.hand_socket.transform = actor._model.transform * torso * at.scaled_local(Vector3.ONE * draw)
