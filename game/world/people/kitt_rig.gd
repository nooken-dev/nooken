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


# The parcel and palms follow the same stride lift as the hips.
static func gait_lift(gait: Gait) -> float:
	return (.017 + .024 * gait.run) * gait.move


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
	if seat >= 1.: return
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


func _legs(hip: Vector3, body: Basis, chain: Dictionary, seat: float) -> void:
	var start := hip + body * _span(_hips, chain.UpLeg)
	var goal: Vector3 = chain.goal
	var axis := start.direction_to(goal)
	var upper: Vector3 = chain.upper
	var lower: Vector3 = chain.lower
	var a := upper.length()
	var b := lower.length()
	var reach := clampf(start.distance_to(goal), absf(a - b) + .001, a + b - .00001)
	var along := (a*a + reach*reach - b*b) / (2. * reach)
	var pole := Vector3((.085 + .12 * seat) * chain.sign, .0, 1.)
	var bend := pole.slide(axis).normalized()
	var thigh := along * axis + sqrt(maxf(0., a*a - along*along)) * bend
	var calf := axis * reach - thigh
	var top := Basis(Quaternion(upper.normalized(), thigh.normalized()))
	var knee := Basis(Quaternion(lower.normalized(), calf.normalized()))
	_orient(chain.UpLeg, body, top)
	_orient(chain.Leg, top, knee)
	_orient(chain.Foot, knee, chain.shoe)


# The shared contact rig has wider shoulders and much shorter palms.
# Blend the directions in chest space before solving the visible chain.
# This keeps Kitt's own bone lengths and roll through the whole reach.
func _reach(actor, chain: Dictionary, gait: Gait) -> float:
	var s: float = chain.sign
	var right := s > .0
	var joy: float = actor._joy
	var thought: float = actor._thinking
	var sleep: float = actor._sleepy
	var phone: float = actor._phone
	var work: float = actor._work
	var carry: float = actor._carry
	var pickup: float = actor._pickup * (1. - carry)
	var stow: float = actor._stow if right else .0
	var check: float = .0 if right else actor._checking
	var waving: float = actor._wave if right else .0
	var reach := joy + thought + sleep + phone + carry + work + pickup + stow + check
	var lap := maxf(.0, actor._sit - reach - waving)
	var weight := clampf(lap + reach, .0, 1.)
	if weight <= .0001: return .0
	var elbow := Vector3(.74 * s, -.86, .26) * lap
	var wrist := Vector3(-.14 * s, -.04, 1.) * lap
	var palm := Vector3(-.14 * s, -.21, 1.) * lap
	if joy > .0:
		var cheer := sin(actor._age * 8.61 + .3 * s)
		elbow += Vector3(s, .16 + .09 * cheer, .42) * joy
		wrist += Vector3(.81 * s, .87 + .14 * cheer, .43) * joy
		palm += Vector3(.61 * s, .91 + .19 * cheer, .42) * joy
	if thought > .0:
		elbow += Vector3(.54 * s, -.35 if right else -.56, .91) * thought
		wrist += (Vector3(-.22, .80, .65) if right else Vector3(.38, -.08, .96)) * thought
		palm += (Vector3(-.38, .94, .29) if right else Vector3(.85, .03, .65)) * thought
	if sleep > .0:
		elbow += Vector3(.37 * s, -.46, .89) * sleep
		wrist += (Vector3(-.41, .29, .91) if right else Vector3(.03, .40, .91)) * sleep
		palm += (Vector3(-.57, .27, .79) if right else Vector3(.16, .66, .79)) * sleep
	if phone > .0:
		elbow += Vector3((.48 + .40 * (1. - phone)) * s, -.46, .86) * phone
		wrist += Vector3((-.03 if right else .065) + s * .33 * (1. - phone), -.17 if right else .25, 1.) * phone
		palm += Vector3(.09 if right else .15, -.12 if right else .09, 1.) * phone
	if carry > .0:
		# Wrap fingers around the sides. For wider objects the hands
		# brace against the rear face instead of stretching the arms.
		var span := clampf((actor.held_size.x - .22) * .59, -.0715, .084)
		var rise := gait_lift(gait)
		var settle := Basis(Vector3.RIGHT, .07 + .95 * rise)
		elbow += settle * Vector3((.69 + 2. * span) * s, -.44, .88) * carry
		var width := (.278 if right else .272) + (.026 + .014 * gait.run) * gait.move + 4. * span
		wrist += settle * Vector3(width * s, -.21, .97) * carry
		palm += settle * Vector3((-.15 + 3. * span) * s, -.24, .94) * carry
	if pickup > .0:
		elbow += Vector3(.48 * s, -.62, .81) * pickup
		wrist += Vector3(-.08 * s, -.51, .87) * pickup
		palm += Vector3(-.10 * s, -.38, .91) * pickup
	if stow > .0:
		elbow += Vector3(.76, -.68, -.43) * stow
		wrist += Vector3(.32, -.93, .24) * stow
		palm += Vector3(.23, -.93, .14) * stow
	if check > .0:
		elbow += Vector3(-.38, -.31, .90) * check
		wrist += Vector3(.72, .02, .69) * check
		palm += Vector3(.68, -.18, .73) * check
	if work > .0:
		var tap := sin(actor._age * 17.32 + .73 * sin(3.6 * actor._age) + s * 1.22)
		var row := sin(actor._age * 3.83 + s * .72)
		var arc := 1. - smoothstep(.78, .99, work)
		var lift := Basis(Vector3.RIGHT, -.400 - .20 * arc if actor._desk.view else .0)
		elbow += lift * Vector3(.50 * s, -.23, 1.) * work
		wrist += lift * Vector3(.10 * s + .07 * row, .225 + .026 * tap, 1.) * work
		palm += lift * Vector3(.18 * s, -.13 + .045 * tap, 1.) * work
	# Separate the palms as they trade places between the chin and the chest.
	elbow.x += 1.2 * s * thought * sleep
	chain.elbow = elbow.normalized()
	chain.wrist = wrist.normalized()
	chain.palm = palm.normalized()
	chain.roll = (-1.47 * check - .84 * s * carry) / weight
	return weight


func _arms(actor, chest: Basis, chain: Dictionary, gait: Gait, free: float, run_phase: float) -> void:
	# Rest is an A-pose. Remove only its lateral angle, leaving the original
	# elbow bend and a little space for the sleeve and hand beside the torso.
	var relax := free * (1. - gait.move)
	if actor._daily.active:
		relax *= 1. - maxf(actor._daily.palms[chain.side].w, actor._daily._hello[chain.side])
	var offset := Basis(Vector3.BACK, -(.34 + .145 * relax) * chain.sign)
	var arm := _rotation(chain.targetArm) * offset
	var forearm := _rotation(chain.targetForearm) * offset
	var hand := _rotation(chain.targetHand) * offset * Basis(Vector3.BACK, .09 * relax * chain.sign)
	# Keep the sleeve from twisting with the wrist. Swing places the elbow
	# exactly as before, with most axial rotation left for the forearm.
	var axis: Vector3 = chain.axis
	var swing := Basis(Quaternion(axis, arm * axis))
	arm = swing.slerp(arm, .18)
	# The arms cross the body on the opposite leg's stride. Let the wrists
	# trail the elbows and fold them on the drive into a run.
	if free * gait.move > .0:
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
	var s: float = chain.sign
	var weight := _reach(actor, chain, gait)
	if s < .0 and actor._checking > .0001:
		# Blend from the free wrist, before the contact rig twists its
		# watch to face the eyes. Applying both turns flips the forearm.
		forearm = arm * Basis(Vector3.RIGHT, -.15)
		hand = forearm * Basis(Vector3.BACK, -.18 * s)
	if weight > .0001:
		var fitted := Basis(Quaternion(axis, chest * chain.elbow))
		var direction: Vector3 = chest * chain.wrist
		var bend := Basis(Quaternion(fitted * chain.forearm, direction)) * fitted
		if chain.roll != .0:
			bend = Basis(direction, chain.roll) * bend
		var fingers := Basis(Quaternion(bend * chain.forearm, chest * chain.palm)) * bend
		var clearance := .21 * sin(PI * weight)
		arm = Basis(chest.z, s * clearance) * arm.slerp(fitted, weight)
		forearm = forearm.slerp(bend, weight)
		hand = hand.slerp(fingers, weight)
	if actor._daily.active:
		var hello: float = actor._daily._hello[chain.side]
		# Lead high reaches with the forearm. Raising the entire upper
		# arm into the head tips the sleeve through the jaw.
		var reach_up: float = actor._daily.palms[chain.side].w * smoothstep(-.44, .18, chest.y.dot(arm * axis))
		arm = Basis(chest.z, -s * (.095 * hello + .48 * reach_up)) * arm
	if s > .0 and actor._tap > .0:
		arm = Basis(chest.z, .06 * actor._tap) * arm
	# A high wave needs a little extra space when the head turns away
	# and the curls swing over the raised sleeve.
	if s > .0 and actor._wave > .0:
		var turn := smoothstep(.08, .14, -actor._part.Head.rotation.y)
		var high := smoothstep(.20, .31, chest.y.dot(arm * axis))
		if high * turn > .0:
			arm = Basis(chest.z, -.11 * high * turn * actor._wave) * arm
	var shoulder := chest.slerp(arm, .24)
	_orient(chain.Shoulder, chest, shoulder)
	_orient(chain.Arm, shoulder, arm)
	_orient(chain.ForeArm, arm, forearm)
	_orient(chain.Hand, forearm, hand)


func apply(actor, grip: Vector2, free: float) -> void:
	var gait: Gait = actor._gait
	var seat: float = actor._sit
	var body := _rotation(_body)
	var hip := skeleton.get_bone_pose(_body).origin + body * _span(_body, _hips)
	# Phase the clip from the same heel strike as the foot solver.
	var run_phase := gait._cycle + gait.support
	var run_weight := gait.run * free
	var record := RunMotion.pose(run_phase)
	var chest := Basis.from_euler(Vector3(record.w * .47, record.z * .78, .0) * run_weight) * body
	hip.y += RunMotion.height(run_phase) * run_weight
	hip.z += .009 * run_weight
	hip.y += gait_lift(gait) * (1. - seat)
	# Keep a little knee bend at full reach, even when the foot is on a bank.
	for chain in _limbs:
		_ankle(chain, gait, seat)
		chain.goal.y -= .032 * seat
		if seat < 1.:
			var offset := body * _span(_hips, chain.UpLeg)
			var delta: Vector3 = hip + offset - chain.goal
			var reach: float = chain.upper.length() + chain.lower.length() - .0024
			var drop := sqrt(maxf(.0, reach * reach - delta.x * delta.x - delta.z * delta.z))
			var band := .022 * gait.move
			var ease := maxf(0., band - absf(delta.y - drop))
			hip.y -= (maxf(.0, delta.y - drop) + .25 * ease * ease / maxf(.00001, band)) * (1. - seat)
	# Roll the pelvis back around the base of the spine to sit. The hidden
	# contact rig has no spine, so copying its lean here would fold the
	# cuffs through the waistband as the knees come up to the chest.
	var pelvis := body
	if seat > .0:
		pelvis = body.slerp(Basis(Vector3.RIGHT, -.55), seat)
		var pivot := _span(_hips, _spine)
		hip += body * pivot - pelvis * pivot
		hip.y -= .030 * seat
	skeleton.set_bone_pose_position(_hips, hip)
	skeleton.set_bone_pose_rotation(_hips, (pelvis * _rest[_hips].basis).get_rotation_quaternion())
	var head := _rotation(_look)
	# Let the eyes look down to the keys or a nearby target while
	# keeping the chin clear of the wrists and raised fingertips.
	if actor._work > .0:
		var pitch := (chest.transposed() * head).get_euler().x
		head *= Basis(Vector3.RIGHT, -maxf(.0, pitch + .10) * actor._work)
	if actor._thinking > .0 and actor._interest > .0:
		var tilt := (chest.transposed() * head).get_euler().x
		var look_down := maxf(.0, tilt + .31)
		head *= Basis(Vector3.RIGHT, -look_down * actor._thinking)
	var spine := body.slerp(chest, .32)
	var upper_spine := body.slerp(chest, .70)
	_orient(_spine, pelvis, spine)
	_orient(_spine1, spine, upper_spine)
	_orient(_spine2, upper_spine, chest)
	var neck := chest.slerp(head, .46 + .12 * run_weight)
	_orient(_neck, chest, neck)
	_orient(_head, neck, head)
	for chain in _limbs:
		_legs(hip, pelvis, chain, seat)
		_arms(actor, chest, chain, gait, free, run_phase)
	for joint in _fingers:
		var turn := Quaternion(joint.axis, joint.angle * grip[joint.side])
		skeleton.set_bone_pose_rotation(joint.bone, joint.bind * turn)
