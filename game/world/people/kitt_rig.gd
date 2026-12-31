extends RefCounted
## Map the island contact targets onto the Red Cap bind pose. Positive X
## is the model's left side and is called R by the island's contact rig.
const PREFIX := "Red_"
const SIDES := ["L", "R"]
const SOURCE := ["R", "L"]
const Gait := preload("res://world/people/gait.gd")
const RunMotion := preload("res://world/people/kitt_run_motion.gd")

const ROLL_STEP := .02
var skeleton: Skeleton3D
var _index := {}
var _rest: Array[Transform3D] = []
var _targets := {}
var _limbs: Array[Dictionary] = []
var _fingers: Array[Dictionary] = []
var _hips: int
var _spine: int
var _chest: int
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
	_chest = _index.Chest
	_neck = _index.Neck
	_head = _index.Head
	_body = _targets.Body
	_look = _targets.Head
	for side in 2:
		var name: String = SOURCE[side]
		var suffix: String = SIDES[side]
		var chain := {}
		for key in ["Clavicle", "Upper_arm", "Forearm", "Hand", "Thigh", "Shin", "Foot"]:
			chain[key] = _index[key + "_" + name]
		for key in ["Arm", "Forearm", "Hand", "Foot"]:
			chain["target" + key] = _targets[key + suffix]
		chain.a = _span(chain.Upper_arm, chain.Forearm).length()
		chain.b = _span(chain.Forearm, chain.Hand).length()
		chain.axis = _span(chain.Upper_arm, chain.Forearm).normalized()
		chain.forearm = _span(chain.Forearm, chain.Hand).normalized()
		var sole := rig.get_node("Trainer" + name) as MeshInstance3D
		var outline := PackedVector2Array()
		for vertex: Vector3 in sole.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var offset := vertex - _rest[chain.Foot].origin
			outline.append(Vector2(-offset.y, offset.z))
		chain.profile = Geometry2D.convex_hull(outline)
		# Integrate the distance the curved sole rolls as its contact
		# moves from tread to toe. Switching pivots directly pops the knee.
		var arc := PackedFloat32Array([.0])
		var previous := _depth(chain.profile, .0)
		for j in range(1, 76):
			var height := _depth(chain.profile, j * ROLL_STEP)
			arc.append(arc[-1] + (previous + height) * .5 * ROLL_STEP)
			previous = height
		chain.arc = arc
		chain.upper = _span(chain.Thigh, chain.Shin)
		chain.lower = _span(chain.Shin, chain.Foot)
		chain.side = side
		chain.sign = -1. if side == 0 else 1.
		chain.release = .0
		_limbs.append(chain)
		for digit in ["Index", "Middle", "Pinky", "Thumb"]:
			for joint in [1, 2]:
				var i: int = _index[digit + "_" + str(joint) + "_" + name]
				# Curl the tips farther than the knuckles. The thumb sweeps
				# in front of the index finger as the hand closes.
				var bend: Vector3 = Vector3.BACK * (-chain.sign * (.30 if joint == 1 else .37))
				if digit == "Thumb":
					bend = Vector3(-.16, .0, -.09 * chain.sign)
				var axis := _rest[i].basis.inverse() * bend
				_fingers.append({ "bone":i, "side":side, "digit":digit, "axis":axis.normalized(),
					"angle":bend.length(), "bind":rig.get_bone_rest(i).basis.get_rotation_quaternion() })


func _span(a: int, b: int) -> Vector3:
	return _rest[b].origin - _rest[a].origin


func _rotation(i: int) -> Basis:
	return (skeleton.get_bone_pose(i).basis * _rest[i].basis.inverse()).orthonormalized()


func _orient(i: int, parent: Basis, rotation: Basis) -> void:
	var p := skeleton.get_bone_parent(i)
	var local := (parent * _rest[p].basis).inverse() * rotation * _rest[i].basis
	skeleton.set_bone_pose_rotation(i, local.get_rotation_quaternion())


static func _depth(profile: PackedVector2Array, pitch: float) -> float:
	var edge := Vector2(cos(pitch), sin(pitch))
	var height := .0
	for point in profile:
		height = maxf(height, point.dot(edge))
	return height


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
	var recovery := smoothstep(.0, .29, t) * (1. - smoothstep(.29, .91, t))
	# The rounded toe starts rolling sooner at a sprint. Release it
	# gradually as the trailing knee passes under the body.
	var roll_in := .62 - .26 * smoothstep(.13, .36, t)
	roll_in += gait.run * (.64 - .53 * smoothstep(.04, .25, t))
	var pitch := foot.pitch + roll_in * maxf(.0, foot.pitch) * gait.move
	pitch += recovery * gait.move * (.07 - .06 * gait.run + .082 * smoothstep(.26, .54, t))
	pitch += .188 * gait.run * smoothstep(.205, .45, t) * (1. - smoothstep(.45, .77, t))
	var drive := RunMotion.weight(gait.run)
	var phase := fposmod(gait._cycle + .5 * chain.side + gait.support, 1.)
	var sprint := RunMotion.sprint(phase / maxf(.001, 2. * gait.support), t)
	pitch = lerpf(pitch, sprint.x, drive)
	var edge := Vector2(cos(pitch), sin(pitch))
	var contact := Vector2.ZERO
	for point: Vector2 in chain.profile:
		if point.dot(edge) > contact.dot(edge):
			contact = point
	var roll := contact.x * edge.y + contact.y * (1. - edge.x)
	if drive > .0:
		var index := maxf(.0, pitch) / ROLL_STEP
		var j := mini(int(index), chain.arc.size() - 2)
		var distance := lerpf(chain.arc[j], chain.arc[j + 1], index - j)
		roll = lerpf(roll, distance, drive)
	var ground := foot.footprint
	# Double support when walking, a distinct airborne beat when running.
	var unload := smoothstep(.125, .40, minf(t, 1. - t))
	var lift := lerpf(.35 * unload, 1. - .67 * smoothstep(.01, .25, t), gait.run)
	ground.y += lerpf(foot.in_air * lift, sprint.z, drive) - foot.in_air
	var level := foot.sole * Basis(Vector3.RIGHT, -foot.pitch)
	var walk := -gait.move * (.010 + .067 * recovery)
	var shift := level.z * (roll + pivot.z + lerpf(walk, sprint.y, drive))
	ground += shift
	# On a bank the ankle rises perpendicular to the ground as the
	# heel lifts. Raising it vertically would slide the sole downhill.
	ground.y -= foot.incline.dot(shift)
	var rise := Vector3.UP * foot.incline.length()
	ground += rise.lerp(foot.incline.normalized(), drive) * contact.dot(edge)
	chain.goal = ground.lerp(chain.goal, seat)
	chain.shoe = (level * Basis(Vector3.RIGHT, pitch)).slerp(shoe, seat)


func _legs(hip: Vector3, body: Basis, chain: Dictionary) -> void:
	var start := hip + body * _span(_hips, chain.Thigh)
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
	_orient(chain.Thigh, body, top)
	_orient(chain.Shin, top, knee)
	_orient(chain.Foot, knee, chain.shoe)


# The short forearm needs the wrist over the near edge of the keyboard.
# Let the knuckles do most of each tap so the shoulders stay quiet.
func _typing_wrist(actor, shoulder: Vector3, s: float, lift: float) -> Vector3:
	var reach: float = actor._focus
	var x := .169 * s + .033 * sin(actor._age * 3.83 + s * .72) * reach
	var row := .191 + .013 * sin(actor._age * 2.93 + s * 1.55) * reach
	var y := (.138 if s < .0 else .141) + .019 * lift
	if actor._desk.view:
		return skeleton.to_local(actor._desk.keyboard.to_global(Vector3(-x, y, row)))
	# Standalone clips have no desk. Use the same reach relative to the torso.
	return Vector3(x / actor._model.scale.y, shoulder.y + y - .15, shoulder.z + .40 - row)


# Solve to the palm on this skin. The island targets were made for a
# longer forearm and a shorter hand, so copying their angles folds the
# fingers into the chest or through the other hand on close reaches.
func _reach(actor, chain: Dictionary, shoulder: Vector3, arm: Basis, forearm: Basis, hand: Basis) -> Array[Basis]:
	var side: int = chain.side
	var s: float = chain.sign
	var hello: float = actor._wave if side else .0
	var lap: float = maxf(.0, actor._sit - actor._work - actor._phone - actor._thinking -
		actor._sleepy - actor._carry - actor._joy - hello - actor._checking)
	var task: float = actor._daily.palms[side].w if actor._daily.active else .0
	var weight := clampf(actor._work + actor._phone + actor._carry + actor._thinking +
		actor._sleepy + lap + actor._pickup + actor._place + (actor._tap if side else .0) + task, .0, 1.)
	if weight < .0001: return [arm, forearm, hand]
	var goal: Vector3 = actor._palms[side]
	var finger := Vector3(-.16 * s, -.15, 1.)
	# The palms face one another around the parcel. Roll inward only when
	# the fingertips need to lie on a keyboard or rest on a knee.
	var flat: float = actor._work + .6 * lap
	var chin: float = actor._thinking if side else .0
	var phone: float = actor._phone
	var sleep: float = actor._sleepy
	goal.x += s * (.019 * lap + .014 * actor._carry + .016 * phone)
	goal.z += .018 * lap + .042 * actor._thinking + .024 * phone
	goal.z += .022 * sleep - (.031 + .018 * actor._sit) * chin
	# As a hand leaves the lap, move it clear of the sleeve before
	# bringing it in towards the cheek.
	goal.z += .28 * lap * (sleep + actor._thinking)
	goal.y += (.014 * actor._sit - .008) * chin + .014 * sleep - .013 * lap
	goal.x += .036 * sleep
	finger = finger.lerp(Vector3(-.125 * s, -.17, 1.), flat)
	finger = finger.lerp(Vector3(-.28 * s, .12, 1.), phone)
	finger = finger.lerp(Vector3(-.13, .96, .25), chin)
	finger = finger.lerp(Vector3(-.28, .73, .76), sleep).normalized()
	var wrist := goal - finger * .077
	var typing := smoothstep(.12, .94, actor._work)
	if typing > .0:
		wrist = wrist.lerp(_typing_wrist(actor, shoulder, s, chain.release), typing)
		wrist.y += .14 * typing * (1. - typing)
	var delta := wrist - shoulder
	var axis := delta.normalized()
	var a: float = chain.a
	var b: float = chain.b
	var reach := clampf(delta.length(), absf(a - b) + .01, a + b - .002)
	var along := (a*a + reach*reach - b*b) / (2. * reach)
	var pole := Vector3(s, -.77, .05).lerp(Vector3(.70 * s, -.90, .0), typing)
	pole = pole.slide(axis).normalized()
	var elbow := axis * along + pole * sqrt(maxf(.0, a*a - along*along))
	var top := Basis(Quaternion(chain.axis, elbow.normalized()))
	var lower := Basis(Quaternion(top * chain.forearm, (axis * reach - elbow).normalized())) * top
	var outside := Vector3.RIGHT.slide(finger).normalized()
	var palm := Basis(outside, -finger, outside.cross(-finger)) * Basis(Vector3.BACK, -lerpf(.38, .154, typing) * s)
	var roll := 1.32 * flat
	if typing > .0:
		roll += typing * (.12 - .02 * chain.release)
	palm = Basis(finger, roll * s) * palm
	return [arm.slerp(top, weight), forearm.slerp(lower, weight), hand.slerp(palm, weight)]


func _arms(actor, chest: Basis, chain: Dictionary, gait: Gait, free: float, run_phase: float) -> void:
	# Rest is an A-pose. Remove only its lateral angle, leaving the original
	# elbow bend and a little space for the sleeve and hand beside the torso.
	var offset := Basis(Vector3.BACK, -(.34 + .13 * free) * chain.sign)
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
		var motion := RunMotion.arm(run_phase + chain.side * PI + .053 * chain.sign * gait.run, gait.run)
		var elbow := Vector3(chain.sign * motion.z, -cos(motion.x), sin(motion.x)).normalized()
		var wrist := Vector3(chain.sign * motion.w, -cos(motion.y), sin(motion.y)).normalized()
		var sleeve := Basis(Quaternion(axis, elbow))
		var bend := Basis(Quaternion(sleeve * chain.forearm, wrist)) * sleeve
		arm = arm.slerp(sleeve, blend)
		forearm = forearm.slerp(bend, blend)
		hand = hand.slerp(Basis(Vector3.RIGHT, (.075 + .158 * gait.run) * cos(run_phase + chain.side * PI - .41)) * bend, blend)
	var open: float = (.26 * actor._stow if chain.side else .0) - .21 * actor._joy
	if absf(open) > .0:
		var widen := Basis(Vector3.BACK, chain.sign * open)
		arm = widen * arm
		forearm = widen * forearm
		hand = widen * hand
	var shoulder := chest.slerp(arm, .09)
	var protract := Basis.IDENTITY
	if actor._desk.view:
		protract = Basis(Vector3.UP, -.17 * chain.sign * actor._work)
	var pivot := skeleton.get_bone_global_pose(chain.Clavicle).origin + protract * shoulder * _span(chain.Clavicle, chain.Upper_arm)
	if actor._work > .0:
		chain.release = smoothstep(-.78, .94, actor._typing_beat(chain.sign))
	var reach := _reach(actor, chain, pivot, arm, forearm, hand)
	if actor._work > .12:
		# The moving clavicle shifts the shoulder after the first solve.
		# Refine from its new pivot to keep the fingertip on the key.
		shoulder = protract * chest.slerp(reach[0], .09)
		pivot = skeleton.get_bone_global_pose(chain.Clavicle).origin + shoulder * _span(chain.Clavicle, chain.Upper_arm)
		reach = _reach(actor, chain, pivot, arm, forearm, hand)
	arm = reach[0]
	forearm = reach[1]
	hand = reach[2]
	# Lead with the elbow as the wrist crosses the front of the jersey.
	# The raised hand can then return to the cheek without cutting the cuff.
	var across: float = actor._sleepy if chain.side else actor._thinking + actor._checking
	if across > .0:
		var path := 4. * across * (1. - across)
		var sweep: float = .28 * path + (.19 * actor._thinking + .16 * actor._checking if not chain.side else .0)
		arm = Basis(Vector3.UP, sweep * chain.sign) * Basis(Vector3.BACK, .24 * path * chain.sign) * arm
	shoulder = protract * chest.slerp(arm, .09)
	_orient(chain.Clavicle, chest, shoulder)
	_orient(chain.Upper_arm, shoulder, arm)
	_orient(chain.Forearm, arm, forearm)
	_orient(chain.Hand, forearm, hand)


func apply(actor, grip: Vector2, gait: Gait, free: float, seat: float) -> void:
	var body := _rotation(_body)
	var hip := skeleton.get_bone_pose(_body).origin + body * _span(_body, _hips)
	var chest := body
	var run_phase := .0
	var run_weight := .0
	var drive := .0
	if gait:
		run_phase = gait._cycle * TAU
		run_weight = gait.run * free
		drive = RunMotion.weight(gait.run) * free
		var stride := gait.move * free
		# Let the pelvis follow the leading thigh while the shoulders
		# counter-rotate. Keep the eye line independent of both.
		# The pelvis leads the push. The free side drops as weight
		# crosses the planted shoe, then rises as the knee comes through.
		var load := cos(run_phase - .16)
		var cross := sin(run_phase + .18)
		var counter := sin(run_phase) * stride
		var pelvis := -.113 * gait.swing * free - .055 * counter
		body = Basis(Vector3.UP, pelvis) * body
		chest = Basis(Vector3.UP, (.148 + .064 * gait.run) * counter) * body
		# The pelvis tips with the first push. The upper spine rounds
		# into the effort while the head keeps looking along the path.
		hip.x -= load * (.006 * stride + .009 * drive)
		hip.z += .007 * sin(2. * run_phase - .67) * drive
		var roll := -load * (.055 * stride + .067 * drive)
		body = Basis.from_euler(Vector3((.220 + .038 * cos(2. * run_phase)) * drive,
			-cross * (.037 * stride + .063 * drive), roll)) * body
		chest = Basis(Vector3.BACK, -.42 * roll) * chest
		chest *= Basis(Vector3.RIGHT, .036 * run_weight + (.523 + .059 * cos(2. * run_phase - .69)) * drive)
		# Weight settles on the support foot before the next push.
		var arc := cos(2. * run_phase - .32)
		# A brief compression and a longer float. Keep the two steps
		# slightly different in strength without changing foot timing.
		var bound := .446 - .023 * cos(2. * run_phase + .18) - .005 * cos(4. * run_phase + 2.2)
		var height := lerpf(.431 + .008 * arc, bound + .002 * load, gait.run)
		hip.y += (.023 + .019 * gait.run) * gait.move * (1. - seat)
		hip.y = lerpf(hip.y, height, stride)
	# Keep a little knee bend at full reach, even when the foot is on a bank.
	for chain in _limbs:
		_ankle(chain, gait, seat)
		if gait and seat < 1.:
			var offset := body * _span(_hips, chain.Thigh)
			var delta: Vector3 = hip + offset - chain.goal
			var reach: float = chain.upper.length() + chain.lower.length() - .0024
			var drop := sqrt(maxf(.0, reach * reach - delta.x * delta.x - delta.z * delta.z))
			var band := .029 * gait.move
			var ease := maxf(0., band - absf(delta.y - drop))
			hip.y -= (maxf(.0, delta.y - drop) + .25 * ease * ease / maxf(.00001, band)) * (1. - seat)
	skeleton.set_bone_pose_position(_hips, hip)
	skeleton.set_bone_pose_rotation(_hips, (body * _rest[_hips].basis).get_rotation_quaternion())
	var nod := .205 + .041 * sin(2. * run_phase - .62)
	var head := _rotation(_look) * Basis.from_euler(Vector3(nod,
		.051 * sin(run_phase - .26), -.061 * cos(run_phase - .87)) * drive)
	var spine := body.slerp(chest, .46 + .17 * drive)
	_orient(_spine, body, spine)
	_orient(_chest, spine, chest)
	var neck := chest.slerp(head, .46 + .12 * run_weight)
	# Reach forward from the base of the neck on the drive so the
	# bouncing nape clears the jersey even at the bottom of a stride.
	var base := skeleton.get_bone_rest(_neck).origin
	skeleton.set_bone_pose_position(_neck, base * (1. + .18 * drive))
	_orient(_neck, chest, neck)
	_orient(_head, neck, head)
	for chain in _limbs:
		_legs(hip, body, chain)
		_arms(actor, chest, chain, gait, free, run_phase)
	for joint in _fingers:
		var curl: float = grip[joint.side]
		if actor._work > .0:
			var press: float = 1. - _limbs[joint.side].release
			# The shorter digits follow the tap enough to clear the
			# adjacent fingers without leading the strike.
			match joint.digit:
				"Index": curl += actor._work * (.13 + .51 * press)
				"Middle": curl += actor._work * (.13 + .36 * press)
				"Pinky": curl += actor._work * (.10 + .21 * press)
				"Thumb": curl += actor._work * (.09 + .41 * press)
		var turn := Quaternion(joint.axis, joint.angle * curl)
		skeleton.set_bone_pose_rotation(joint.bone, joint.bind * turn)
