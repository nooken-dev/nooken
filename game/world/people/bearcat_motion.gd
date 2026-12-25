extends RefCounted
## The connected tail follows a moving centre line. Root motion travels
## down the chain with a delay, while the coat responds to local movement.

# Direction at each link, measured from the extended Run and coiled Sit poses.
const TRAIL := [16., 22., 25., 23., 22., 23., 27., 31., 35., 35., 28., 13., -8., -34., -66., -101.]
const CURL := [
	Vector3(.98, .1, -.1), Vector3(1., 0., 0.), Vector3(.99, -.01, .05),
	Vector3(.88, -.45, .15), Vector3(.67, -.72, .14), Vector3(.82, -.55, .16),
	Vector3(1., 0, .05), Vector3(.87, .44, -.1), Vector3(.61, .77, -.15),
	Vector3(.31, .94, -.05), Vector3(-.04, .99, .02), Vector3(-.45, .86, .07),
	Vector3(-.84, .54, .03), Vector3(-.98, .07, -.05), Vector3(-.87, -.41, -.09),
	Vector3(-.45, -.89, -.14)]

var _rig: Skeleton3D
var _tail := PackedInt32Array()
var _ears := PackedInt32Array()
var _hinges: Array[Transform3D] = []
var _bind: Array[Transform3D] = []
var _steps := PackedVector3Array()
var _root: Vector3
var _trail: Array[Quaternion]
var _curl: Array[Quaternion]
var _coat := {}
var _rest := {}
var _motion := PackedVector3Array()
var _turn := .0
var _heading := .0
var _origin := Vector3.ZERO
var _initialized := false
var _dt := .0
var _ruff := Vector3.ZERO
var _belly := Vector3.ZERO


func _init(rig: Skeleton3D) -> void:
	_rig = rig
	for key in [&"Body", &"Head", &"Chest", &"Neck", &"Ruff", &"Bib", &"Belly", &"Fringe"]:
		var index := rig.find_bone(key)
		_coat[key] = index
		_rest[key] = rig.get_bone_global_rest(index)
	for key in [&"EarL", &"EarR"]:
		var index := rig.find_bone(key)
		_ears.append(index)
		var hinge := rig.get_bone_global_rest(index)
		hinge.origin -= _rest.Head.origin
		_hinges.append(hinge)
	var stream := []
	for i in TRAIL.size():
		var index := rig.find_bone("Tail%02d" % (i + 1))
		_tail.append(index)
		var joint := rig.get_bone_global_rest(index)
		if i: _steps.append(joint.origin - _bind.back().origin)
		_bind.append(joint)
		stream.append(Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(TRAIL[i])).rotated(Vector3.UP, -.17))
	_root = _bind[0].origin - _rest.Body.origin
	_steps.append(_bind[-1].basis.y * _steps[-1].length())
	_motion.resize(_tail.size())
	_trail = _bend(stream)
	_curl = _bend(CURL)


# Keep the inside of the sculpted hook on the inside of each new bend.
# Anchor its roll at the crest and carry that orientation out to each end.
func _crest(tangents, i: int) -> Basis:
	var along: Vector3 = tangents[i].normalized()
	var normal := along.cross(tangents[i + 1]).normalized()
	return Basis(along, normal.cross(along), normal)


func _bend(target: Array) -> Array[Quaternion]:
	const CREST := 12
	var rotations: Array[Quaternion] = []
	rotations.resize(_steps.size())
	rotations[CREST] = (_crest(target, CREST) * _crest(_steps, CREST).transposed()).get_rotation_quaternion()
	for direction: int in [-1, 1]:
		var i := CREST + direction
		while i >= 0 and i < rotations.size():
			var previous := rotations[i - direction]
			var swing := Quaternion((previous * _steps[i]).normalized(), target[i].normalized())
			rotations[i] = (swing * previous).normalized()
			i += direction
	# Ease out the twist where the tail meets the pelvis.
	for i in 8:
		var hinge := Quaternion(_steps[i].normalized(), target[i].normalized())
		rotations[i] = hinge.slerp(rotations[i], smoothstep(0., 8., float(i)))
	return rotations


func advance(actor, dt: float) -> void:
	_dt = dt
	var origin: Vector3 = actor._frame.origin
	var heading: float = actor.rotation.y
	var yaw := wrapf(heading - _heading, -PI, PI)
	if not _initialized or origin.distance_to(_origin) > .74:
		_initialized = true
		_turn = .0
		_ruff = Vector3.ZERO
		_belly = Vector3.ZERO
		_motion.fill(Vector3(.0, .0, .38))
	else:
		_turn = clampf((_turn - yaw) * exp(-dt * 7.4), -.79, .79)
	_origin = origin
	_heading = heading


func _at(key: StringName, parent: StringName, frame: Transform3D) -> Transform3D:
	return Transform3D(frame.basis, frame * (_rest[key].origin - _rest[parent].origin))


func _joint(key: StringName, frame: Transform3D) -> void:
	frame.basis *= _rest[key].basis
	_rig.set_bone_pose(_coat[key], frame)


func _pelt(actor, body: Transform3D, head: Transform3D) -> void:
	var run = actor._courier.gallop
	var chest := _at(&"Chest", &"Body", body)
	var belly := _at(&"Belly", &"Body", body)
	var neck := _at(&"Neck", &"Chest", chest).interpolate_with(_at(&"Neck", &"Head", head), .57)
	if run.weight > .0:
		chest = chest.interpolate_with(run.chest, run.weight)
		neck = neck.interpolate_with(run.neck, run.weight)
		belly = belly.interpolate_with(run.belly, run.weight)
	_joint(&"Chest", chest)
	_joint(&"Neck", neck)

	# The neck carries the top of the collar. Delay the outer points of
	# the bib and apron separately as the body rises past them.
	var collar := _at(&"Ruff", &"Chest", chest).interpolate_with(_at(&"Ruff", &"Neck", neck), .37)
	if _ruff == Vector3.ZERO: _ruff = collar.origin
	if _belly == Vector3.ZERO: _belly = belly.origin
	_ruff = _ruff.lerp(collar.origin, 1. - exp(-19. * _dt))
	_belly = _belly.lerp(belly.origin, 1. - exp(-13. * _dt))
	var lag := (_ruff - collar.origin).limit_length(.072)
	var drag := (_belly - belly.origin).limit_length(.091)
	var breath := sin(actor._age * 2.83)
	var flutter := Vector3(-lag.y - 1.3 * lag.z - .037 * breath, .0, 1.9 * lag.x)
	collar.basis *= Basis.from_euler(flutter)
	_joint(&"Ruff", collar)
	var bib := _at(&"Bib", &"Ruff", collar)
	bib.basis *= Basis.from_euler(flutter * 1.24)
	bib.origin += lag * .15
	_joint(&"Bib", bib)
	var shift := Vector3(-1.23 * drag.z - drag.y + .028 * breath, .0, 1.7 * drag.x + .08 * _turn)
	belly.basis *= Basis.from_euler(shift)
	_joint(&"Belly", belly)
	var fringe := _at(&"Fringe", &"Belly", belly)
	fringe.basis *= Basis.from_euler(shift * .94 + Vector3(.202 * run.weight, .0, .0))
	fringe.origin += drag * .13
	_joint(&"Fringe", fringe)


func pose(actor) -> void:
	var gait = actor._gait
	var age: float = actor._age
	var body: Transform3D = actor._part.Body.transform
	var head: Transform3D = body * actor._part.Head.transform
	_pelt(actor, body, head)
	var running: float = actor._courier.gallop.weight
	for i in 2:
		var side := -1. if i == 0 else 1.
		var flick := maxf(.0, sin(age * 1.19 + 1.7 * i))
		var perk: float = .085 * actor._wave + .14 * actor._joy - .23 * actor._sleepy
		perk += .034 * sin(age * 2.83 + i) + .12 * pow(flick, 24.) * sin(age * 17.9)
		var flap: float = .054 * gait.bounce - .075 * gait.jog - .134 * running
		var hinge := _hinges[i]
		hinge.basis = Basis.from_euler(Vector3(flap, 0., side * perk)) * hinge.basis
		_rig.set_bone_pose(_ears[i], head * hinge)

	var seated: float = maxf(actor._sit, actor._knockout)
	var joint := body * _root
	# Propagate carriage, steering and vertical momentum in small substeps.
	# This keeps the same delay on a low frame rate and a high-refresh display.
	var guide := Vector3(lerpf(.158 * gait.move, 1., running), _turn, joint.y)
	var steps := maxi(1, ceili(_dt * 120.))
	var response := 1. - exp(-60. * _dt / steps)
	for step in steps:
		var follow := guide
		for i in _motion.size():
			_motion[i] = _motion[i].lerp(follow, response)
			follow = _motion[i]

	for i in _tail.size():
		var t := float(i) / (_tail.size() - 1)
		var movement := _motion[i]
		var yaw := (.43 + .56 * t) * movement.y + .082 * sin(age * 1.54 - t * 3.5)
		var pitch := 1.45 * (movement.z - joint.y) + .031 * sin(age * 2.04 - t * 3.8)
		var sway: float = .064 * sin(age * 1.7 - t * 3.2) + .032 * gait.sway * (1. - t)
		var tilt := Basis.from_euler(Vector3(pitch, yaw, sway) * (1. - .81 * seated))
		var heading := Quaternion.IDENTITY.slerp(_trail[i], movement.x).slerp(_curl[i], seated)
		var rotation := tilt * Basis(heading)
		_rig.set_bone_pose(_tail[i], Transform3D(rotation * _bind[i].basis, joint))
		joint += rotation * _steps[i]
