extends RefCounted
## Secondary motion follows the large gestures of the skeleton.
const Tail = preload("res://world/people/bearcat_tail.gd")

var _rig: Skeleton3D
var _tail: Tail
var _volume := PackedInt32Array()
var _bind: Array[Transform3D] = []
var _ears := PackedInt32Array()
var _hinges: Array[Transform3D] = []
var _coat := {}
var _rest := {}
var _turn := .0
var _heading := .0
var _origin := Vector3.ZERO
var _initialized := false
var _dt := .0
var _tips := [Vector2.ZERO, Vector2.ZERO]
var _mane := Vector3.ZERO
var _ruff := Vector3.ZERO
var _bib := Vector3.ZERO
var _belly := Vector3.ZERO
var _fringe := Vector3.ZERO


func _init(rig: Skeleton3D, links: PackedStringArray, ridge: Dictionary) -> void:
	_rig = rig
	_tail = Tail.new(rig, ridge)
	for key in links:
		var index := rig.find_bone(key)
		var bind := rig.get_bone_global_rest(index)
		_bind.append(bind if _volume.size() % 3 == 0 else bind.affine_inverse())
		_volume.append(index)
	for key in [&"Body", &"Head", &"Chest", &"Neck", &"Ruff", &"Bib", &"Belly", &"Fringe", &"ManeL", &"ManeR",
			&"CheekL", &"CheekR", &"WhiskerL", &"WhiskerR", &"WhiskerTipL", &"WhiskerTipR"]:
		var index := rig.find_bone(key)
		_coat[key] = index
		_rest[key] = rig.get_bone_global_rest(index)
	for key in [&"EarL", &"EarR"]:
		var index := rig.find_bone(key)
		_ears.append(index)
		var hinge := rig.get_bone_global_rest(index)
		hinge.origin -= _rest.Head.origin
		_hinges.append(hinge)


func advance(actor, dt: float) -> void:
	_dt = dt
	var origin: Vector3 = actor._frame.origin
	var heading: float = actor.rotation.y
	var yaw := wrapf(heading - _heading, -PI, PI)
	if not _initialized or origin.distance_to(_origin) > .74:
		_initialized = true
		_turn = .0
		_mane = Vector3.ZERO
		_ruff = Vector3.ZERO
		_bib = Vector3.ZERO
		_belly = Vector3.ZERO
		_fringe = Vector3.ZERO
		_tips.fill(Vector2.ZERO)
		_tail.reset()
	else:
		_turn = clampf((_turn - yaw) * exp(-dt * 7.4), -.79, .79)
	_origin = origin
	_heading = heading


func _at(key: StringName, parent: StringName, frame: Transform3D) -> Transform3D:
	return Transform3D(frame.basis, frame * (_rest[key].origin - _rest[parent].origin))


func _joint(key: StringName, frame: Transform3D) -> void:
	frame.basis *= _rest[key].basis
	_rig.set_bone_pose(_coat[key], frame)


# Match the two equally weighted targets of Blender's Armature constraint.
# The halfway rotation preserves the cross section. The cross product keeps
# the centre on the rotation arc when the two joints also translate.
func _volumes() -> void:
	for i in range(0, _volume.size(), 3):
		var a := _rig.get_bone_pose(_volume[i + 1]) * _bind[i + 1]
		var b := _rig.get_bone_pose(_volume[i + 2]) * _bind[i + 2]
		var middle := a.interpolate_with(b, .5)
		var turn := (middle.basis * a.basis.transposed()).get_rotation_quaternion()
		var axis := Vector3(turn.x, turn.y, turn.z) / turn.w
		middle.origin -= .5 * axis.cross(b.origin - a.origin)
		_rig.set_bone_pose(_volume[i], middle * _bind[i])


func _pelt(actor, body: Transform3D, head: Transform3D) -> void:
	var run = actor._courier.gallop
	if run.weight > .0:
		# The torso and head have already crossed into the quadruped
		# pose. Interpolate the roots of the fur from the upright rig once.
		body = run.upright
		head = run.look
	var chest := _at(&"Chest", &"Body", body)
	var belly := _at(&"Belly", &"Body", body)
	var neck := _at(&"Neck", &"Chest", chest).interpolate_with(_at(&"Neck", &"Head", head), .57)
	var collar := _at(&"Ruff", &"Chest", chest).interpolate_with(_at(&"Ruff", &"Neck", neck), .37)
	var bib := _at(&"Bib", &"Ruff", collar)
	var fringe := _at(&"Fringe", &"Belly", belly)
	if run.weight > .0:
		chest = run.around_hip(chest, run.chest)
		neck = run.around_hip(neck, run.neck)
		collar = run.around_hip(collar, run.ruff)
		bib = run.around_hip(bib, run.bib)
		belly = run.around_hip(belly, run.belly)
		fringe = run.around_hip(fringe, run.fringe)
	_joint(&"Chest", chest)
	_joint(&"Neck", neck)

	# Each lock has a sewn edge and a flexible end. The short collar
	# follows the jaw first. The long apron takes longer to settle. Use
	# the moving joint frame so gravity and drag still read on all fours.
	_ruff = _follow(_ruff, collar.origin, 23.)
	_bib = _follow(_bib, bib.origin, 16.)
	_belly = _follow(_belly, belly.origin, 18.)
	_fringe = _follow(_fringe, fringe.origin, 12.)
	var breath: float = sin(actor._age * 2.83)
	var inhale: float = .031 * breath + .046 * actor._courier._sniff
	var lift := _flutter(collar, _ruff, -inhale)
	bib = lift * collar.affine_inverse() * bib
	_joint(&"Ruff", lift)
	_joint(&"Bib", _flutter(bib, _bib, -.021 * breath))
	var drag := _flutter(belly, _belly, .027 * breath)
	fringe = drag * belly.affine_inverse() * fringe
	_joint(&"Belly", drag)
	_joint(&"Fringe", _flutter(fringe, _fringe, .018 * sin(actor._age * 2.83 - .82)))


func _follow(last: Vector3, target: Vector3, rate: float) -> Vector3:
	return target if last == Vector3.ZERO else target.lerp(last, exp(-rate * _dt))


func _flutter(frame: Transform3D, follow: Vector3, roll: float) -> Transform3D:
	var lag := frame.basis.transposed() * (follow - frame.origin).limit_length(.079)
	frame.basis *= Basis.from_euler(Vector3(roll - .81 * lag.y - 1.13 * lag.z, .032 * _turn,
		1.46 * lag.x + .073 * _turn))
	frame.origin += frame.basis * lag * .095
	return frame


func _whiskers(actor, head: Transform3D, sweep: Vector3, i: int, side: float, run: float) -> void:
	var root := &"WhiskerL" if i == 0 else &"WhiskerR"
	var tip := &"WhiskerTipL" if i == 0 else &"WhiskerTipR"
	var cheek := &"CheekL" if i == 0 else &"CheekR"
	var sniff: float = actor._courier._sniff
	var droop: float = actor._sleepy + actor._knockout
	var lift: float = .142 * sniff - .16 * droop + .031 * sin(actor._age * 2.83 - .51 * i)
	lift += 1.57 * sweep.y + .038 * actor._gait.bounce
	var wind: float = .22 * run - .118 * sniff - .081 * actor._interest - sweep.z
	var angle := Vector2(wind, lift)
	var base := _at(root, &"Head", head)
	base.basis *= Basis.from_euler(Vector3(.0, side * wind, side * lift))
	_joint(root, base)
	_tips[i] = angle.lerp(_tips[i], exp(-19. * _dt))
	var arc: Vector2 = _tips[i] * 1.42 - angle
	var end := _at(tip, root, base)
	end.basis *= Basis.from_euler(Vector3(.0, side * arc.x, side * arc.y))
	_joint(tip, end)
	var lock := _at(cheek, &"Head", head)
	var rise: float = .68 * sweep.y + .039 * actor._joy + .024 * sniff - .031 * droop
	lock.basis *= Basis.from_euler(Vector3(.0, side * (.11 * run - sweep.z), rise * side))
	_joint(cheek, lock)


func pose(actor) -> void:
	var gait = actor._gait
	var age: float = actor._age
	var body: Transform3D = actor._part.Body.transform
	var head: Transform3D = body * actor._part.Head.transform
	_pelt(actor, body, head)
	_volumes()
	var running: float = actor._courier.gallop.weight
	var poll := head * Vector3(.0, .208, -.182)
	if _mane == Vector3.ZERO: _mane = poll
	_mane = _mane.lerp(poll, 1. - exp(-17. * _dt))
	var sweep := (head.basis.transposed() * (_mane - poll)).limit_length(.06)
	for i in 2:
		var side := -1. if i == 0 else 1.
		var flick := maxf(.0, sin(age * 1.19 + 1.7 * i))
		var perk: float = .085 * actor._wave + .14 * actor._joy - .23 * actor._sleepy
		perk += .13 * actor._thinking * -side - .11 * actor._knockout
		perk += .169 * maxf(.0, side * actor._courier._ear)
		perk += .034 * sin(age * 2.83 + i) + .12 * pow(flick, 24.) * sin(age * 17.9)
		var flap: float = .054 * gait.bounce - .075 * gait.jog - .134 * running
		var hinge := _hinges[i]
		var swivel: float = .26 * actor._glance.x - side * (.16 * running + .085 * actor._checking)
		swivel += .21 * actor._courier._ear
		hinge.basis = Basis.from_euler(Vector3(flap, swivel, side * perk)) * hinge.basis
		_rig.set_bone_pose(_ears[i], head * hinge)

		var key := &"ManeL" if i == 0 else &"ManeR"
		var lock := _at(key, &"Head", head)
		var fan := .054 * running + .026 * sin(age * 2.83 - .76 * i)
		lock.basis *= Basis.from_euler(Vector3(fan + .207 * running - 1.3 * sweep.z, -.71 * sweep.x, 1.28 * sweep.x + side * (fan + .044 * running)))
		_joint(key, lock)
		_whiskers(actor, head, sweep, i, side, running)

	_tail.pose(actor, body, _turn, _dt)
