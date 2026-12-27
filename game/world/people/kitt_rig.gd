extends RefCounted
## Drive the FBX armature from island motion targets. The imported local bone
## lengths and roll are kept for every joint, including the phalanges and toes.
const PREFIX := "mixamorig_"
const SIDES := ["L", "R"]
# The player faces +Z in Nooken. Mixamo names the sides anatomically.
const SOURCE := ["Right", "Left"]
const Gait := preload("res://world/people/gait.gd")
const RunMotion := preload("res://world/people/kitt_run_motion.gd")

var skeleton: Skeleton3D
var _index := {}
var _rest: Array[Transform3D] = []
var _targets := {}
var _limbs: Array[Dictionary] = []
var _fingers: Array[Dictionary] = []
var _hips: int
var _spine: int
var _spine1: int
var _spine2: int
var _neck: int
var _head: int
var _body: int
var _look: int


func _init(rig: Skeleton3D) -> void:
	skeleton = rig
	for i in rig.get_bone_count():
		var key := String(rig.get_bone_name(i))
		_rest.append(rig.get_bone_global_rest(i))
		if key.begins_with(PREFIX):
			_index[key.trim_prefix(PREFIX)] = i
		else:
			_targets[key] = i
	_hips = _index.Hips
	_spine = _index.Spine
	_spine1 = _index.Spine1
	_spine2 = _index.Spine2
	_neck = _index.Neck
	_head = _index.Head
	_body = _targets.Body
	_look = _targets.Head
	for side in 2:
		var name: String = SOURCE[side]
		var suffix: String = SIDES[side]
		var chain := {}
		for key in ["Shoulder", "Arm", "ForeArm", "Hand", "UpLeg", "Leg", "Foot"]:
			chain[key] = _index[name + key]
		for key in ["Arm", "Forearm", "Hand", "Foot"]:
			chain["target" + key] = _targets[key + suffix]
		chain.axis = _span(chain.Arm, chain.ForeArm).normalized()
		chain.forearm = _span(chain.ForeArm, chain.Hand).normalized()
		var sole := rig.get_node("KittSole" + suffix) as MeshInstance3D
		var outline := PackedVector2Array()
		for vertex: Vector3 in sole.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var offset := vertex - _rest[chain.Foot].origin
			outline.append(Vector2(-offset.y, offset.z))
		chain.profile = Geometry2D.convex_hull(outline)
		chain.upper = _span(chain.UpLeg, chain.Leg)
		chain.lower = _span(chain.Leg, chain.Foot)
		chain.side = side
		chain.sign = -1. if side == 0 else 1.
		_limbs.append(chain)
		for digit in ["Index", "Middle", "Ring", "Pinky", "Thumb"]:
			for joint in [1, 2]:
				var i: int = _index[name + "Hand" + digit + str(joint)]
				var axis := _rest[i].basis.inverse() * Vector3.BACK
				var angle := .09 if digit == "Thumb" else .19
				_fingers.append({ "bone":i, "side":side, "axis":axis.normalized(),
					"angle":-chain.sign * angle, "bind":rig.get_bone_rest(i).basis.get_rotation_quaternion() })


func _span(a: int, b: int) -> Vector3:
	return _rest[b].origin - _rest[a].origin


func _rotation(i: int) -> Basis:
	return (skeleton.get_bone_pose(i).basis * _rest[i].basis.inverse()).orthonormalized()


func _orient(i: int, parent: Basis, rotation: Basis) -> void:
	var p := skeleton.get_bone_parent(i)
	var local := (parent * _rest[p].basis).inverse() * rotation * _rest[i].basis
	skeleton.set_bone_pose_rotation(i, local.get_rotation_quaternion())


# Roll each sole around its own contact patch. Preserve the footprint on
# the bank even though the imported ankle is higher than the shared target.
func _ankle(chain: Dictionary, gait: Gait, seat: float) -> void:
	var shoe := _rotation(chain.targetFoot)
	var ankle := skeleton.get_bone_pose(chain.targetFoot).origin
	var pivot := _span(chain.targetFoot, chain.Foot)
	chain.goal = ankle + shoe * Vector3(.0, pivot.y, pivot.z)
	chain.shoe = shoe
	if not gait or seat >= 1.: return
	var foot := gait.feet[chain.side]
	var t := foot.flight
	# Roll around the sneaker's toe. Keep the toe down as the knee
	# passes the support leg, then ease into heel strike.
	var recovery := smoothstep(.0, .29, t) * (1. - smoothstep(.34, .78, t))
	var pitch := foot.pitch + .52 * maxf(.0, foot.pitch) * gait.move
	pitch += recovery * gait.move * (.07 - .045 * gait.run + .14 * smoothstep(.26, .54, t))
	var edge := Vector2(cos(pitch), sin(pitch))
	var contact := Vector2.ZERO
	for point: Vector2 in chain.profile:
		if point.dot(edge) > contact.dot(edge):
			contact = point
	var roll := contact.x * edge.y + contact.y * (1. - edge.x)
	var ground := foot.footprint
	# Double support when walking, a distinct airborne beat when running.
	var unload := smoothstep(.125, .40, minf(t, 1. - t))
	var lift := lerpf(.64 * unload, 1. - .71 * smoothstep(.01, .23, t), gait.run)
	ground.y -= foot.in_air * (1. - lift)
	var level := foot.sole * Basis(Vector3.RIGHT, -foot.pitch)
	var swing := RunMotion.recovery(t) * gait.run
	ground.y += .010 * swing.y
	var shift := level.z * (roll + pivot.z - recovery * gait.move * .05 + .062 * swing.x)
	ground += shift
	ground.y += contact.dot(edge) * foot.incline.length() - foot.incline.dot(shift)
	chain.goal = ground.lerp(chain.goal, seat)
	chain.shoe = (level * Basis(Vector3.RIGHT, pitch)).slerp(shoe, seat)


func _legs(hip: Vector3, body: Basis, chain: Dictionary) -> void:
	var start := hip + body * _span(_hips, chain.UpLeg)
	var goal: Vector3 = chain.goal
	var axis := start.direction_to(goal)
	var upper: Vector3 = chain.upper
	var lower: Vector3 = chain.lower
	var a := upper.length()
	var b := lower.length()
	var reach := clampf(start.distance_to(goal), absf(a - b) + .001, a + b - .00001)
	var along := (a*a + reach*reach - b*b) / (2. * reach)
	var pole := Vector3(.085 * chain.sign, .0, 1.)
	var bend := pole.slide(axis).normalized()
	var thigh := along * axis + sqrt(maxf(0., a*a - along*along)) * bend
	var calf := axis * reach - thigh
	var top := Basis(Quaternion(upper.normalized(), thigh.normalized()))
	var knee := Basis(Quaternion(lower.normalized(), calf.normalized()))
	_orient(chain.UpLeg, body, top)
	_orient(chain.Leg, top, knee)
	_orient(chain.Foot, knee, chain.shoe)


func _arms(chest: Basis, chain: Dictionary, gait: Gait, free: float, run_phase: float) -> void:
	# Rest is an A-pose. Remove only its lateral angle, leaving the original
	# elbow bend and a little space for the sleeve and hand beside the torso.
	var offset := Basis(Vector3.BACK, -.34 * chain.sign)
	var arm := _rotation(chain.targetArm) * offset
	var forearm := _rotation(chain.targetForearm) * offset
	var hand := _rotation(chain.targetHand) * offset
	# Keep the sleeve from twisting with the wrist. Swing places the elbow
	# exactly as before, with most axial rotation left for the forearm.
	var axis: Vector3 = chain.axis
	var swing := Basis(Quaternion(axis, arm * axis))
	arm = swing.slerp(arm, .18)
	# The arms cross the body on the opposite leg's stride. Let the wrists
	# trail the elbows and fold them on the drive into a run.
	if gait and free * gait.move > .0:
		var blend := free * gait.move
		var phase := TAU * gait._cycle
		var drive: float = -chain.sign * sin(phase + .1)
		var trail: float = -chain.sign * sin(phase - .18)
		var pump := RunMotion.pose(run_phase + float(chain.side) * .5)
		var upper := lerpf(.49 * drive - .13, pump.x, gait.run)
		var lower := lerpf(.49 * trail + .16, pump.y, gait.run)
		# Open the elbow while the hand passes the hip. It can swing
		# inward again once the forearm is clear of the shirt.
		var passing := 1. - smoothstep(.32, .97, absf(trail))
		var flare := lerpf(.86 + .27 * passing, .68 + .16 * passing, gait.run)
		var spread := lerpf(.41 + .14 * passing - .27 * trail, .33 + .23 * (1. - smoothstep(.78, 1.42, lower)), gait.run)
		var elbow := Vector3(chain.sign * flare, -cos(upper), sin(upper)).normalized()
		var wrist := Vector3(chain.sign * spread, -cos(lower), sin(lower)).normalized()
		var sleeve := Basis(Quaternion(axis, elbow))
		var bend := Basis(Quaternion(sleeve * chain.forearm, wrist)) * sleeve
		arm = arm.slerp(sleeve, blend)
		forearm = forearm.slerp(bend, blend)
		hand = hand.slerp(Basis(Vector3.RIGHT, .12 * gait.run) * bend, blend)
	var shoulder := chest.slerp(arm, .24)
	_orient(chain.Shoulder, chest, shoulder)
	_orient(chain.Arm, shoulder, arm)
	_orient(chain.ForeArm, arm, forearm)
	_orient(chain.Hand, forearm, hand)


func apply(grip := Vector2.ZERO, gait: Gait = null, free := .0, seat := .0) -> void:
	var body := _rotation(_body)
	var hip := skeleton.get_bone_pose(_body).origin + body * _span(_body, _hips)
	var chest := body
	var run_phase := .0
	var run_weight := .0
	if gait:
		# Phase the clip from the same heel strike as the foot solver.
		run_phase = gait._cycle + gait.support
		run_weight = gait.run * free
		var record := RunMotion.pose(run_phase)
		chest = Basis.from_euler(Vector3(record.w * .47, record.z * .78, .0) * run_weight) * body
		hip.y += RunMotion.height(run_phase) * run_weight
		hip.z += .009 * run_weight
		hip.y += (.017 + .024 * gait.run) * gait.move * (1. - seat)
	# Keep a little knee bend at full reach, even when the foot is on a bank.
	for chain in _limbs:
		_ankle(chain, gait, seat)
		if gait and seat < 1.:
			var offset := body * _span(_hips, chain.UpLeg)
			var delta: Vector3 = hip + offset - chain.goal
			var reach: float = chain.upper.length() + chain.lower.length() - .0024
			var drop := sqrt(maxf(.0, reach * reach - delta.x * delta.x - delta.z * delta.z))
			var band := .022 * gait.move
			var ease := maxf(0., band - absf(delta.y - drop))
			hip.y -= (maxf(.0, delta.y - drop) + .25 * ease * ease / maxf(.00001, band)) * (1. - seat)
	skeleton.set_bone_pose_position(_hips, hip)
	skeleton.set_bone_pose_rotation(_hips, (body * _rest[_hips].basis).get_rotation_quaternion())
	var head := _rotation(_look)
	var spine := body.slerp(chest, .32)
	var upper_spine := body.slerp(chest, .70)
	_orient(_spine, body, spine)
	_orient(_spine1, spine, upper_spine)
	_orient(_spine2, upper_spine, chest)
	var neck := chest.slerp(head, .46 + .12 * run_weight)
	_orient(_neck, chest, neck)
	_orient(_head, neck, head)
	for chain in _limbs:
		_legs(hip, body, chain)
		_arms(chest, chain, gait, free, run_phase)
	for joint in _fingers:
		var turn := Quaternion(joint.axis, joint.angle * grip[joint.side])
		skeleton.set_bone_pose_rotation(joint.bone, joint.bind * turn)
