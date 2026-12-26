extends RefCounted
## A prehensile tail. Pose directions live in actor space so a nod or a
## spine stretch can't propagate an unintended rotation through all 16 links.
const TRAIL := [26., 21., 19., 20., 25., 33., 42., 51., 54., 49., 35., 13., -16., -48., -81., -115.]
# Swing around the right haunch and bring the end up beside the lap.
const WRAP := [16., 8., 1., -11., -22., -17., -3., 19., 43., 69., 96., 122., 146., 172., 203., 242.]
const WRAP_DEPTH := [-.48, -.23, .03, .27, .38, .42, .47, .41, .33, .22, .17, .13, .08, .06, .0, -.115]
# The curled end slides under the parcel from the right.
const SCOOP := [-49., -28., -6., 18., 39., 53., 64., 76., 94., 113., 134., 155., 174., 184., 190., 194.]
# When lying on the back local +Z points away from the floor.
const REST := [-13., -12., -5., 3., 12., 22., 36., 49., 67., 81., 94., 105., 115., 127., 151., 174.]

var _rig: Skeleton3D
var _tail := PackedInt32Array()
var _bind: Array[Transform3D] = []
var _steps := PackedVector3Array()
var _root: Vector3
var _trail: Array[Quaternion]
var _bank := PackedVector3Array()
var _wrap: Array[Quaternion]
var _rest: Array[Quaternion]
var _scoop: Array[Quaternion]
var _loaded: Array[Basis] = []
var _support: Array[PackedVector3Array] = []
var _motion := PackedVector3Array()
var _reset := true


func _init(rig: Skeleton3D, ridge: Dictionary) -> void:
	_rig = rig
	var stream := []
	var seated := []
	var fallen := []
	var scoop := []
	for i in TRAIL.size():
		var name := "Tail%02d" % (i + 1)
		var index := rig.find_bone(name)
		_support.append(ridge.get(name, PackedVector3Array()))
		_tail.append(index)
		var joint := rig.get_bone_global_rest(index)
		if i: _steps.append(joint.origin - _bind.back().origin)
		_bind.append(joint)
		var u := float(i) / (TRAIL.size() - 1)
		var along := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(TRAIL[i]))
		var yaw := lerpf(-.54, .77, smoothstep(.08, .8, u))
		stream.append(along.rotated(Vector3.UP, yaw))
		_bank.append(Vector3.RIGHT.rotated(Vector3.UP, yaw))
		var seat := Vector3.RIGHT.rotated(Vector3.BACK, deg_to_rad(WRAP[i]))
		seat.z = WRAP_DEPTH[i]
		seated.append(seat.normalized())
		var curl := Vector3.RIGHT.rotated(Vector3.BACK, deg_to_rad(REST[i]))
		curl.z = -.27 * (1. - smoothstep(.0, .15, u)) + .117 * sin(PI * smoothstep(.14, .46, u))
		curl.z += -.007 + .048 * smoothstep(.77, 1., u)
		fallen.append(curl.normalized())
		scoop.append(Vector3.RIGHT.rotated(Vector3.DOWN, deg_to_rad(SCOOP[i])))
	_root = _bind[0].origin - rig.get_bone_global_rest(rig.find_bone("Body")).origin
	_steps.append(_bind[-1].basis.y * _steps[-1].length())
	_motion.resize(_tail.size())
	_trail = _bend(stream)
	_wrap = _bend(seated)
	_rest = _bend(fallen)
	_scoop = _bend(scoop)
	_loaded.resize(_steps.size())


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
	# Distribute the difference in roll along the arc. Leaving it
	# at the base pulls a diagonal crease through the fur on a run.
	var axis: Vector3 = target[0].normalized()
	var hinge := Quaternion(_steps[0].normalized(), axis)
	var delta := hinge * rotations[0].inverse()
	var roll := wrapf(2. * atan2(Vector3(delta.x, delta.y, delta.z).dot(axis), delta.w), -PI, PI)
	for i in CREST:
		var unwind := Quaternion(target[i].normalized(), roll * (1. - float(i) / CREST))
		rotations[i] = (unwind * rotations[i]).normalized()
	return rotations


func reset() -> void:
	_reset = true


func _follow(guide: Vector3, dt: float) -> void:
	if _reset:
		_reset = false
		_motion.fill(guide)
	# Substeps keep the delay from the rump to the tip stable at 30–144 Hz.
	var steps := maxi(1, ceili(dt * 120.))
	var response := 1. - exp(-62. * dt / steps)
	for step in steps:
		var lead := guide
		for i in _motion.size():
			_motion[i] = _motion[i].lerp(lead, response)
			lead = _motion[i]


# The parcel rides on the last two tufts. Keep the heel of the curl
# clear of the feet, and bank around the rump as the shoulders go down.
func collect(actor, body: Transform3D) -> void:
	var run = actor._courier.gallop
	if run.scoop == .0: return
	var gait = actor._gait
	var w: float = run.weight
	var root := body * _root
	var upright: Transform3D = run.upright if w > .0 else body
	var grip: Transform3D = upright * actor._parcel
	var broad := smoothstep(.21, .48, actor.held_size.x)
	var deep := smoothstep(.09, .48, actor.held_size.z)
	var height: float = .5 * actor.held_size.y + .124 + deep * (.005 + .021 * sin(PI * w))
	height += .003 * smoothstep(.065, .274, actor.held_size.x)
	var pulse := sin(TAU * float(gait._cycle) - .85)
	var t: float = run._ramp
	var side := smoothstep(.0, .538, t)
	var back := smoothstep(.38, 1., t)
	var point := grip.origin
	point.x = lerpf(point.x, .775 + .047 * pulse, side)
	point.y = lerpf(point.y, root.y + height + .113 + .035 * pulse, back)
	point.z = lerpf(point.z, root.z - .055 - .069 * pulse, back)
	point.z += sin(PI * smoothstep(.0, .665, t)) * .127
	# Slip out under an open palm when delivering a thin letter.
	var thin := 1. - smoothstep(.035, .193, minf(actor.held_size.y, actor.held_size.z))
	point.y -= .129 * thin * smoothstep(.0, .15, t) * (1. - smoothstep(.34, .61, t))
	var corner := Vector3(.086 * broad, 0., -.128 * deep) * (1. - back)
	var target := point - root - Vector3.UP * height + corner
	# Solve the curvature for the required reach. The lengths of all
	# sixteen links are fixed. The parcel sits halfway along link 15.
	var curl := 1.
	var span := Vector3.ZERO
	var angle := atan2(target.z, target.x) - 1.46
	var reach := Vector2(Vector2(target.x, target.z).length(), target.y)
	for pass_index in 4:
		span = Vector3.ZERO
		var yaw_rate := Vector2.ZERO
		var curl_rate := Vector2.ZERO
		for i in 15:
			var rest_angle := deg_to_rad(SCOOP[i])
			var steer := smoothstep(.3, 4.6, i)
			var bend := rest_angle - 1.46
			var base := -.893 + .334 * i - back * 1.18
			var a := lerpf(base, 1.46 + angle + bend * curl, steer)
			var along := Vector3.RIGHT.rotated(Vector3.DOWN, a)
			along *= _steps[i].length() * (.55 if i == 14 else 1.)
			span += along
			var adjust := Vector2(-along.z, along.x) * steer
			yaw_rate += adjust
			curl_rate += adjust * bend
			_loaded[i] = Basis(Vector3.DOWN, a - rest_angle) * Basis(_scoop[i])
		if pass_index < 3:
			var error := Vector2(target.x, target.z).normalized() * reach.length() - Vector2(span.x, span.z)
			var det := yaw_rate.cross(curl_rate)
			if absf(det) > .001:
				angle += clampf(error.cross(curl_rate) / det, -.65, .65)
				curl = clampf(curl + yaw_rate.cross(error) / det, .2, 1.32)
	var aim := Basis(Quaternion(span.normalized(), target.normalized()))
	_loaded[15] = _loaded[14] * Basis(_scoop[14]).transposed() * Basis(_scoop[15])
	for i in _loaded.size(): _loaded[i] = aim * _loaded[i]
	if w > .0:
		var level := Basis(Vector3.BACK, .043 * pulse)
		var carry := Transform3D(grip.basis.slerp(level, side), root + aim * span + Vector3.UP * height - corner)
		var contact := _contact(root, carry, .5 * actor.held_size)
		carry.origin += carry.basis.y * contact * smoothstep(.0, .15, t)
		actor._parcel = body.affine_inverse() * carry


# Fit the bottom of the load to the loop, including the curved sides of
# the last tufts. Feather the edge of the footprint between surface samples.
func _contact(root: Vector3, parcel: Transform3D, half: Vector3) -> float:
	var inverse := parcel.affine_inverse()
	var lift := -INF
	for i in _loaded.size():
		if not _support[i].is_empty():
			var frame := inverse * Transform3D(_loaded[i] * _bind[i].basis, root)
			for p in frame * _support[i]:
				var edge := maxf(.0, maxf(absf(p.x) - half.x, absf(p.z) - half.z))
				lift = maxf(lift, p.y - .91 * edge)
		root += _loaded[i] * _steps[i]
	return lift + half.y - .001


func pose(actor, body: Transform3D, turn: float, dt: float) -> void:
	var gait = actor._gait
	var age: float = actor._age
	var running: float = actor._courier.gallop.weight
	var joint := body * _root
	var seated: float = actor._sit
	var down := smoothstep(.0, 1., actor._knockout)
	# Roll the first tuft to the exposed side of the rump during a fall.
	joint += Vector3(.053, .003, -.013) * down
	var free := (1. - seated) * (1. - down)
	var trail: float = .095 * gait.move + .185 * actor._sleepy + .119 * actor._pickup + .086 * actor._carry
	var guide := Vector3(lerpf(trail, 1., running), turn, joint.y)
	_follow(guide, dt)
	# Curl the very end on a thought, flick it out on the second beat
	# of a greeting. The base keeps the broader counter-swing of the hips.
	var feeling: float = .28 * actor._thinking - .18 * actor._wave * sin(age * 7.6)
	feeling += .215 * actor._joy * sin(actor._joy_time * 8.6 - .75)
	var glance: float = absf(actor._glance.x) * .27
	var beat := TAU * float(gait._cycle)
	for i in _tail.size():
		var t := float(i) / (_tail.size() - 1)
		var follow := _motion[i]
		var heading := Quaternion.IDENTITY.slerp(_trail[i], follow.x)
		heading = heading.slerp(_wrap[i], seated).slerp(_rest[i], down)
		# Inertia measures the change in the *root* height. The height
		# along the arc already comes from the sculpture.
		var pitch := 1.29 * (follow.z - guide.z) + .044 * sin(age * 2.04 - t * 3.8)
		pitch += .11 * gait.move * sin(beat + .69 - 3.9 * t) * (1. - follow.x)
		pitch -= glance * (1. - follow.x) + .46 * sin(seated * PI) + .17 * sin(down * PI)
		var yaw := (.45 + .56 * t) * follow.y + .103 * sin(age * 1.54 - t * 3.5)
		var sway: float = .068 * sin(age * 1.7 - t * 3.2) + .06 * gait.sway * (1. - t)
		sway -= .041 * (1. - follow.x)
		# The hook opens after the push, then curls under as the landing
		# travels down the tail. Swing in the bend plane of the trailing
		# plume so the end follows through without a twist at the crest.
		var wave := beat + 1.28 - 4.54 * t
		var stream := follow.x * running
		var arc := .241 * sin(wave) + .079 * sin(2. * wave - .52) * (1. - t)
		arc += .34 * smoothstep(.53, 1., t) * sin(wave - .48)
		var bank := _bank[i] * arc
		bank.y += .118 * sin(beat - .8 - 4.27 * t)
		var tilt := (Vector3(pitch, yaw, sway) + bank * stream) * free
		tilt.y += .426 * seated * smoothstep(.0, .86, maxf(actor._joy, actor._wave))
		tilt.z += .046 * down * sin(age * 2.83 - 2.5 * t) * t
		tilt.z += .041 * seated * sin(age * 2.32 - t * 3.9)
		tilt.z += (feeling + .10 * sin(age * 3.7 - t * 6.1)) * smoothstep(.69, 1., t) * (1. - down)
		var rotation := Basis.from_euler(tilt) * Basis(heading)
		if actor._courier.gallop.scoop > .0:
			var pickup: float = actor._courier.gallop._handoff
			var arc_out := sin(PI * pickup) * smoothstep(.0, .235, pickup)
			var high := smoothstep(.11, .46, actor.held_size.y) if actor._carry > .01 else .5
			rotation = rotation.slerp(_loaded[i], smoothstep(.0, .73, pickup))
			var drop := smoothstep(.46, .74, pickup)
			var bow := Vector3(lerpf(-.216, .058, drop), 1.18, -.233 + .41 * high * drop)
			rotation = Basis.from_euler(bow * arc_out) * rotation
		_rig.set_bone_pose(_tail[i], Transform3D(rotation * _bind[i].basis, joint))
		joint += rotation * _steps[i]
