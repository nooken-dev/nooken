extends RefCounted
## One-shot player motion layered over the live gait. All points below are in
## the torso's frame. No tracks own the root, feet, view or a carried prop.

const LENGTH := {
	"place": .65, "move": .70, "hang": .88, "build": .86,
	"message": .94, "greet": 1.02
}

var active := false
var looking := false
var focus := Vector3.INF
var body := Vector3.ZERO
var head := Vector3.ZERO
var expression := Vector3.ZERO  # smile, eyelids, brow lift
# Each xyz target is premultiplied by its weight w. Blending two gestures
# never drags the elbow toward an arbitrary point as the weights change.
var palms: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]
var _wrist: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _lift := Vector2.ZERO
var _hello := Vector2.ZERO
var _flutter := .0
var _time := .0
var _length := .0
var _kind := ""
var _goal := Vector3.INF
var _side := 1.
var _face_only := false
var _space := 1.


func begin(which: String, point: Vector3, frame: Transform3D) -> bool:
	# A batch of deliveries can produce several events. Never restart a
	# response, stack notifications, or take over a deliberate motion.
	if which == "message":
		if active:
			return false
		point = Vector3.INF
	var side := 1.
	if point.is_finite():
		var local := frame.affine_inverse() * point
		if Vector2(local.x, local.z).length_squared() > 3.4 * 3.4:
			return false
		if local.x < -.11:
			side = -1.
	_side = side
	_kind = which
	_length = LENGTH[which]
	_goal = point
	_time = .0
	_face_only = false
	active = true
	return true


func release() -> void:
	if active and _kind:
		_kind = ""
		_length = .0
		_time = .0
		looking = false


func clip() -> StringName:
	return StringName(_kind) if not _face_only and _time < _length else &""


func progress() -> float:
	return _time / _length if _length > 0. else 0.


func _beat(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, t) * (1. - smoothstep(peak, end, t))


# Use the clearance solver's last contact planes before posing the arms.
# Read the available distance from the resting stance, not the changing
# silhouette, so a raised hand never pushes a planted character backwards.
func _room(actor) -> void:
	_space = 1.
	var greeting := _kind == "greet" and _time == .0
	# From the side a wave can disappear behind the hat. Choose the near
	# hand once, before the greeting starts, unless it would touch a wall.
	if greeting and actor.is_inside_tree():
		var camera: Camera3D = actor.get_viewport().get_camera_3d()
		if camera:
			var direction: Vector3 = actor.global_position.direction_to(camera.global_position)
			var near: float = direction.dot(actor.global_basis.x)
			if absf(near) > .47:
				_side = signf(near)
	if not actor._walls:
		return
	var left := true
	var right := true
	for i in actor._walls._planes.size():
		# A zero reserve protects the back of a low chair or table during
		# a squeeze. It does not constrain a free-standing gesture.
		if actor._walls._reserve[i] == .0:
			continue
		var plane: Vector4 = actor._walls._planes[i]
		var gap := plane.w + Vector2(plane.x, plane.y).dot(actor._walls._offset)
		# Compare the world-space gap with reach in the skeleton's units.
		gap /= actor._frame.basis.x.length()
		if gap >= .78:
			continue
		_space = minf(_space, smoothstep(.585, .78, gap))
		var side: float = actor._frame.basis.x.normalized().dot(Vector3(-plane.x, .0, -plane.y))
		if side < -.3:
			left = false
		elif side > .3:
			right = false
	if greeting:
		if not left and not right:
			_face_only = true
		elif not left or not right:
			_side = 1. if right else -1.


func update(actor, action: String, dt: float) -> void:
	if actor._seated or action:
		if _kind == "greet" and (_face_only or _time <= .1) and not actor._seated and action in ["phone", "carry"]:
			_face_only = true
		else:
			release()
	_room(actor)
	_time += dt
	var t := minf(1., _time / _length) if _length else 1.
	var pose := _kind if t < 1. else ""
	var goal := Vector3(.0, .51, .82)
	if _goal.is_finite():
		goal = actor._frame.affine_inverse() * _goal
		if Vector2(goal.x, goal.z).length_squared() > 4. * 4.:
			release()
			pose = ""
	looking = not pose.is_empty() and .03 < t and t < .78 and not _face_only and _space > .92
	focus = _goal
	var turn := clampf(atan2(goal.x, maxf(.13, goal.z)), -1.22, 1.22)
	var high := smoothstep(.13, 1.05, goal.y)
	var brace := 1. - _space
	var mobile: float = 1. - .20 * actor._gait.move - .35 * actor._gait.run
	var strength := .0 if _face_only else mobile
	var moving: float = actor._gait.move
	var envelope := smoothstep(.0, .32, t) * (1. - smoothstep(.55, .94, t))
	var beat := _beat(t, .07, .39, .77)
	var settle := _beat(t, .43, .64, .97)
	var waist := Vector3.ZERO
	var glance := Vector3.ZERO
	var face := Vector3.ZERO
	var press := .0
	match pose:
		"place":
			waist = Vector3((.175 - .14 * high) * beat, .23 * turn * envelope, -.045 * _side * beat)
			glance = Vector3(.088 * beat - .044 * settle, .0, .045 * _side * settle)
		"move":
			press = smoothstep(.22, .61, t)
			waist = Vector3(.116 * beat, (.245 * turn + _side * (.48 * press - .24)) * envelope, -.107 * _side * settle)
			glance = Vector3(.07 * settle, -.14 * _side * press * envelope, .0)
		"hang":
			waist = Vector3(-.072 * beat, .26 * turn * envelope, .104 * _side * (beat - settle))
			glance = Vector3(-.103 * beat, .0, -.17 * _side * settle)
			face.z = .009 * settle
		"build":
			press = _beat(t, .14, .35, .49) + .90 * _beat(t, .47, .64, .81)
			waist = Vector3(.127 * press - .065 * envelope, .23 * turn * envelope - .123 * _side * press, .056 * _side * press)
			glance = Vector3(.063 * press, .0, -.057 * _side * settle)
		"message":
			var listen := _beat(t, .0, .19, .37)
			waist = Vector3(-.111 * listen + .062 * settle, -.127 * beat, -.081 * envelope)
			glance = Vector3(-.155 * listen + .204 * beat, .21 * beat, .177 * envelope)
			face = Vector3(envelope, _beat(t, .47, .61, .76), .019 * listen)
		"greet":
			waist = Vector3(.119 * beat - .048 * settle, .163 * turn * envelope, .123 * _side * envelope)
			glance = Vector3(-.148 * envelope - .053 * beat + .064 * settle, .0, -.078 * _side * beat)
			face = Vector3(envelope, _beat(t, .18, .34, .52), .008 * settle)
	# A new action can interrupt any frame. Low-pass the pose, never queue it.
	var ease := 1. - exp(-minf(32., 4. + 126. * _time) * dt)
	body = body.lerp(waist * strength * _space, ease)
	head = head.lerp(glance * strength * _space, ease)
	expression = expression.lerp(face, ease)
	_flutter = lerpf(_flutter, sin((t - .16) * TAU * 2.68), ease)
	for i in 2:
		var side := -1. if i == 0 else 1.
		var lead := side == _side
		var point := Vector3.ZERO
		var lift := .0
		var wrist := Vector3.ZERO
		var wave := .0
		var reach := .0 if _face_only else envelope
		match pose:
			"place":
				point = Vector3(side * (.174 + .079 * settle) + .062 * turn,
					.103 + .173 * high + .136 * _beat(t, .0, .19, .4) + .112 * moving, .263 + .105 * beat)
				wrist.x = -.21 * beat + .18 * settle
			"move":
				point = Vector3(.219 * side + .057 * turn + _side * (.181 * press - .083),
					.14 + .157 * high + .067 * beat + .072 * moving, .292 + .052 * beat)
				wrist.y = .31 * _side * (press - .5)
			"hang":
				var level := .058 * _side * side * (beat - .65 * settle)
				point = Vector3(.356 * side + .062 * turn, .466 + level - .061 * brace, .269 + .056 * beat)
				lift = .062
				wrist = Vector3(-.32, .0, side * (.17 - .18 * settle))
			"build":
				if lead:
					point = Vector3(.357 * side + .042 * turn, .429 - .219 * press, .242 + .113 * press)
					wrist.x = -.35 + .46 * press
					lift = .054 * (1. - press)
				else:
					point = Vector3(.26 * side + .044 * turn, .231 + .051 * press, .304)
			"message":
				point = Vector3(.151, .29, .274)
				reach *= float(lead)
				wrist = Vector3(.28, -.24, -.35)
			_:
				if pose == "greet" and lead:
					wave = reach
				reach = .0
		point.x = side * clampf(side * point.x, .151 + .025 * brace, .211 + .245 * _space)
		point.z = lerpf(point.z, minf(point.z, .262), brace)
		var target := Vector4(point.x, point.y, point.z, 1.) * reach
		palms[i] = palms[i].lerp(target, ease)
		_hello[i] = lerpf(_hello[i], wave, ease)
		_wrist[i] = _wrist[i].lerp(wrist * reach, ease)
		_lift[i] = lerpf(_lift[i], lift * reach, ease)
	if _time > _length + .25:
		active = false
		body = Vector3.ZERO
		head = Vector3.ZERO
		expression = Vector3.ZERO


func arm(i: int, upper: Node3D, lower: Node3D, hand: Node3D) -> void:
	upper.position.y += _lift[i]
	var side := -1. if i == 0 else 1.
	# Swing the cuff clear of the satchel and the leading knee on the
	# way to the first reach and again as the running swing resumes.
	if palms[i].w > .0001:
		var clear := smoothstep(.0, .71, palms[i].w)
		upper.rotation.z += (.17 + .37 * _space) * side * clear
		upper.rotation.x = lerpf(upper.rotation.x, -.18, clear)
	var wave := _hello[i]
	if wave > .0001:
		var sleeve := Vector3(.21, -.166 * side, side * (1.71 + .084 * _flutter))
		var elbow := Vector3(.08, .0, side * (.74 + .34 * _flutter))
		upper.rotation = upper.rotation.lerp(sleeve, wave)
		lower.rotation = lower.rotation.lerp(elbow, wave)
		hand.rotation.z += .21 * side * _flutter * wave
	hand.rotation += _wrist[i]
