extends RefCounted
## Bramble's imported skin follows the crew's gaze, sole contacts and task targets.
## All distances here are in the unscaled rig, with +Z pointing out of the nose.
const Model := preload("res://world/people/bramble.glb")
const Wardrobe := preload("res://world/people/agent_wardrobe.gd")
const Gait := preload("res://world/people/gait.gd")
const Lids := preload("res://world/people/bramble_eyes.gdshader")
const SEAT := .255
const PAD_HEIGHT := .202
const FALL_SAMPLE_STEP := 7
# Tangent angles at equal distances along the tail, in radians. A straight
# bind pose lets the same skin form a spiral, an open wave or a flat sweep.
const CURL := [-.37, -.29, -.16, .10, .56, 1.18, 1.96, 2.74, 3.50, 4.22, 5.19]
const UNROLL := [
	[-.09, -.17, -.17, -.09, .15, .57, 1.21, 2.05, 2.99, 3.90, 4.82],
	[.04, -.03, -.09, -.15, -.17, -.09, .21, .95, 2.07, 3.20, 4.29],
	[.17, .18, .13, .0, -.19, -.36, -.38, -.09, .80, 1.97, 3.10],
]
const TRAIL := [.16, .28, .29, .18, .04, -.15, -.30, -.34, -.18, .27, 1.08]
const WRAP := [.29, 1.07, 1.97, 2.43, 2.81, 3.16, 3.42, 3.67, 4.13, 4.65, 4.96]

var skeleton: Skeleton3D
var head := Node3D.new()
var _chest := Node3D.new()
var _bones := {}
var _rest: Array[Transform3D] = []
var _rotation: Array[Basis] = []
var _origin: PackedVector3Array
var _tail: Array[int] = []
var _bends: Array[Array] = []
var _resting := PackedFloat32Array()
var coat: MeshInstance3D
var _takes := {}
var _tracks := {}
var _greeting := .0
var _tuft: Array[int] = []
var _sides: Array[Dictionary] = []
var _seat_fold: int
var _bound_fold: int
var gallop := .0
var _extension := .0
var _wrap := .0
var _stride_phase := .0
var _bound_phase := .0
var _incline := .0
var _tail_grade := .0
var _tail_move := .0
var _swing := .0
var _swing_speed := .0
var _paws := .0
static var _fall_points := PackedVector3Array()
static var _fall_joints := PackedInt32Array()
static var _fall_weights := PackedFloat32Array()


func _init(rig: Node3D, parts: Dictionary) -> void:
	for part in parts.values():
		if part is MeshInstance3D and part.name not in [&"Phone", &"Notebook", &"Pencil"]:
			part.layers = 0
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var model := Model.instantiate()
	rig.add_child(model)
	skeleton = model.get_node("Bramble/Skeleton3D")
	rig.add_child(head)
	rig.add_child(_chest)
	for i in skeleton.get_bone_count():
		_bones[skeleton.get_bone_name(i)] = i
		var rest := skeleton.get_bone_global_rest(i).orthonormalized()
		_rest.append(rest)
		_origin.append(rest.origin)
		_rotation.append(Basis.IDENTITY)
	for i in 28:
		_tail.append(_bones["Tail%02d" % (i + 1)])
		var t := (i + .5) / 28.
		var profile := [_curve(CURL, t)]
		for shape in UNROLL:
			profile.append(_curve(shape, t))
		profile.append(_curve(TRAIL, t))
		_bends.append(profile)
		_resting.append(_curve(WRAP, t) - .60)
	for i in 4:
		_tuft.append(_bones["Tuft%02d" % (i + 1)])
	# The imported armature names the character's own left side L (+X).
	coat = skeleton.get_node("Coat")
	_seat_fold = coat.find_blend_shape_by_name("SeatFold")
	_bound_fold = coat.find_blend_shape_by_name("BoundFold")
	var material := coat.mesh.surface_get_material(0) as StandardMaterial3D
	var skin := ShaderMaterial.new()
	skin.shader = Lids
	skin.set_shader_parameter(&"portrait", material.albedo_texture)
	if RenderingServer.get_current_rendering_method() != &"gl_compatibility":
		skin.set_shader_parameter(&"nap", material.normal_texture)
	coat.material_override = skin
	var player: AnimationPlayer = model.get_node("AnimationPlayer")
	for key in [&"Idle", &"Walk", &"Wave"]:
		var take := player.get_animation(key)
		_takes[key] = take
		var tracks := {}
		for i in take.get_track_count():
			if take.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				var joint := take.track_get_path(i).get_subname(0)
				tracks[_bones[joint]] = i
		_tracks[key] = tracks
	for prefix in ["R_", "L_"]:
		var side := {}
		for key in ["Thigh", "Calf", "Foot", "Clavicle", "Upperarm", "Forearm", "Hand", "Ear", "Cheek", "Fringe"]:
			side[key] = _bones[prefix + key]
		_sides.append(side)


func fit(item: Node3D, accessory: int) -> void:
	if accessory == Wardrobe.SCARF:
		_chest.add_child(item)
		item.position = Vector3(.0, -.176, .025)
		item.scale = Vector3(1.04, .92, 1.24)
		return
	head.add_child(item)
	match accessory:
		Wardrobe.SPECTACLES:
			item.scale = Vector3(.81, .81, .83)
			item.position = Vector3(.0, -.072, -.03)
		Wardrobe.HEADSET:
			item.scale = Vector3(.83, .83, .88)
			item.position = Vector3(.0, -.038, -.009)
		Wardrobe.BERET:
			item.position = Vector3(.075, -.018, -.018)
			item.scale = Vector3.ONE * .83
			item.rotation.z = -.18


func fallen_bounds(frame: Transform3D) -> AABB:
	# Use a sparse sample of the coat for the brief fall and recovery.
	# This follows the curled skin without a GPU readback.
	if _fall_points.is_empty():
		var vertices := coat.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = vertices[Mesh.ARRAY_VERTEX]
		var joints: PackedInt32Array = vertices[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = vertices[Mesh.ARRAY_WEIGHTS]
		for i in range(0, points.size(), FALL_SAMPLE_STEP):
			_fall_points.append(points[i])
			var start := i * 4
			for slot in range(start, start + 4):
				_fall_joints.append(joints[slot])
				_fall_weights.append(weights[slot])
	var poses: Array[Transform3D] = []
	for bind in coat.skin.get_bind_count():
		var joint: int = _bones[coat.skin.get_bind_name(bind)]
		poses.append(frame * skeleton.get_bone_global_pose(joint) * coat.skin.get_bind_pose(bind))
	var bounds := AABB(frame * _origin[_bones.Hip], Vector3.ZERO)
	for i in _fall_points.size():
		var point := Vector3.ZERO
		var start := i * 4
		for slot in range(start, start + 4):
			point += _fall_weights[slot] * (poses[_fall_joints[slot]] * _fall_points[i])
		bounds = bounds.expand(point)
	return bounds


func _span(a: int, b: int) -> Vector3:
	return _rest[b].origin - _rest[a].origin


func _pivot(i: int) -> Vector3:
	var parent := skeleton.get_bone_parent(i)
	return _origin[parent] + _rotation[parent] * _span(parent, i)


# Convert an absolute rotation from bind space back through the parent's roll.
# Each joint rotates about its current pivot.
func _turn(i: int, basis: Basis) -> void:
	var parent := skeleton.get_bone_parent(i)
	var inverse := (_rotation[parent] * _rest[parent].basis).transposed()
	_origin[i] = _pivot(i)
	_rotation[i] = basis
	skeleton.set_bone_pose_rotation(i, (inverse * basis * _rest[i].basis).get_rotation_quaternion())


# Translate a pivot in bind-space axes while preserving its parent's roll.
func _offset_joint(i: int, basis: Basis, offset: Vector3) -> void:
	_turn(i, basis)
	var parent := skeleton.get_bone_parent(i)
	var inverse := (_rotation[parent] * _rest[parent].basis).transposed()
	_origin[i] += offset
	skeleton.set_bone_pose_position(i, skeleton.get_bone_rest(i).origin + inverse * offset)


func _bend(a: int, b: int, paw: int, target: Vector3, pole: Vector3, pad: Basis,
		weight := 1., upper_pose := Basis.IDENTITY, lower_pose := Basis.IDENTITY) -> void:
	var upper := _span(a, b)
	var lower := _span(b, paw)
	var reach := target - _pivot(a)
	var axis := reach.normalized()
	var d := clampf(reach.length(), absf(upper.length() - lower.length()) + .001,
		upper.length() + lower.length() - .0001)
	var along := (upper.length_squared() - lower.length_squared() + d * d) / (2. * d)
	var height := sqrt(maxf(.0, upper.length_squared() - along * along))
	var elbow := axis * along + pole.slide(axis).normalized() * height
	var top := Basis(Quaternion(upper.normalized(), elbow.normalized()))
	var bottom := Basis(Quaternion((top * lower).normalized(), (axis * d - elbow).normalized())) * top
	_turn(a, upper_pose.slerp(top, weight))
	_turn(b, lower_pose.slerp(bottom, weight))
	_turn(paw, pad)


# A short double suspension gallop. Stagger the two hind pushes, then the
# forepaw catches half a cycle later. Move backward at ground speed in stance.
func _stride(gait: Gait, side: float, front: bool) -> Vector3:
	var stride := gait.speed / gait.cadence
	var duty := minf(.31, .268 / maxf(.001, stride))
	var phase := fposmod(gait._cycle - (.49 if front else .0) - side * .055 + duty * .5, 1.)
	var offset := stride * (duty * .5 - phase)
	var lift := .0
	if phase >= duty:
		var t := (phase - duty) / (1. - duty)
		offset = stride * duty * (smoothstep(.0, 1., t) - .5)
		offset -= stride * (1. - duty) * (t * pow(1. - t, 9.) - (1. - t) * pow(t, 9.))
		# Extend during suspension, then gather under the body for the next push.
		var flight := pow(sin(PI * t), 2.)
		offset += (.152 if front else -.105) * flight - .021 * sin(TAU * t) * sin(PI * t)
		lift = (.124 if front else .117) * flight
	return Vector3(side * (.241 if front else .20), lift, offset + (.364 if front else -.339))


# Only swing rotates the paw. A change in terrain raises the whole leg.
func _grounded(actor, point: Vector3) -> Vector3:
	if actor.floor_height.is_valid():
		var frame: Transform3D = actor._frame
		var world := frame * point
		var ground: float = actor.floor_height.call(Vector2(world.x, world.z))
		point.y += clampf((ground - frame.origin.y) / frame.basis.y.length(), -.14, .14)
	return point


func _hind(actor, i: int, s: float, sit: float) -> void:
	var chain := _sides[i]
	var foot: Gait.Foot = actor._gait.feet[i]
	var target := foot.footprint + Vector3(.065 * s, .110 + .135 * absf(sin(foot.pitch)), .09 * sin(foot.pitch))
	var pad := foot.sole
	if gallop > .0:
		var contact := _stride(actor._gait, s, false)
		target = target.lerp(_grounded(actor, contact) + Vector3.UP * .11, gallop)
		var kick := lerpf(7.9, 1.1, smoothstep(-.47, -.19, contact.z))
		pad = pad.slerp(Basis(Vector3.RIGHT, kick * contact.y), gallop)
	if sit > .0:
		var fold := smoothstep(.10, .89, sit)
		var haunch := Vector3(.302 * s, SEAT + .11, .094)
		target = target.lerp(haunch, fold)
		target.y += .035 * sin(PI * fold)
		pad = pad.slerp(Basis(Vector3.UP, -.055 * s), sit)
	if actor._field and actor._field.dangle > .0:
		var shoe: Node3D = actor._part.FootL if i == 0 else actor._part.FootR
		var hanging: Vector3 = actor._rig.to_local(shoe.global_position)
		target = target.lerp(hanging, actor._field.dangle)
	var knee := Vector3((.17 + 2.0 * gallop) * s, .0, 1.).lerp(Vector3(.98 * s, .55, .40), sit)
	_bend(chain.Thigh, chain.Calf, chain.Foot, target, knee, pad)


# The Tripo clips are local joint rotations. Convert each one into the
# rotation relative to its rest frame before adding shoulder and task motion.
func _sample(key: StringName, bone: int, at: float) -> Quaternion:
	var index: int = _tracks[key].get(bone, -1)
	if index < 0: return skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
	var take: Animation = _takes[key]
	return take.rotation_track_interpolate(index, fposmod(at, take.length))


func _arm_motion(actor, bone: int) -> Basis:
	var gait: Gait = actor._gait
	var q := _sample(&"Idle", bone, actor._age)
	if gait.move > .0:
		var clip: Animation = _takes.Walk
		# The first pose is a right heel strike. Use the same phase as the
		# hind paw so its opposite forepaw swings forward on contact.
		var at := fposmod(gait._cycle + gait.support, 1.) * clip.length * .5
		q = q.slerp(_sample(&"Walk", bone, at), gait.move)
	if actor._wave > .0:
		q = q.slerp(_sample(&"Wave", bone, _greeting), actor._wave)
	return _rest[skeleton.get_bone_parent(bone)].basis * Basis(q) * _rest[bone].basis.transposed()


func _front(actor, i: int, s: float, sit: float, body: Basis) -> void:
	var chain := _sides[i]
	var collar := body * _arm_motion(actor, chain.Clavicle)
	# On all fours, give the forelegs room to pass along the chest.
	var shoulder_slide := Vector3(.031 * s, .0, .021) * gallop + Vector3(.0, -.012, .019) * sit
	_offset_joint(chain.Clavicle, collar.slerp(body, maxf(sit, gallop)), shoulder_slide)
	var upper := collar * _arm_motion(actor, chain.Upperarm)
	var lower := upper * _arm_motion(actor, chain.Forearm)
	var pad := lower * _arm_motion(actor, chain.Hand)
	var target := _pivot(chain.Upperarm) + upper * _span(chain.Upperarm, chain.Forearm)
	target += lower * _span(chain.Forearm, chain.Hand)
	var reach: float = maxf(actor._remote, maxf(actor._carry, actor._phone))
	reach = maxf(reach, maxf(actor._thinking, actor._sleepy))
	reach = maxf(reach, maxf(actor._work, actor._joy))
	reach = maxf(reach, maxf(actor._motion, actor._stow))
	if i == 0: reach = maxf(reach, actor._checking)
	if actor._field: reach = maxf(reach, actor._field.amount[i])
	if actor._daily.active: reach = maxf(reach, actor._daily.palms[i].w)
	_paws = minf(_paws, 1. - reach)
	if sit > .0:
		# Carry the forepaws over the haunches before planting them.
		var reach_forward := smoothstep(.02, .355, sit)
		var plant := smoothstep(.315, .93, sit)
		var wrist := Vector3(.122 * s, SEAT + PAD_HEIGHT - .013, .318)
		var swing := sin(PI * plant)
		target.x = lerpf(target.x, wrist.x, plant)
		target.y = lerpf(target.y, wrist.y, plant) + .145 * swing
		target.z = lerpf(target.z, wrist.z, reach_forward) + .155 * swing
		pad = pad.slerp(Basis.from_euler(Vector3(-.20, .0, -.58 * s)), plant)
	if reach > .0:
		var side = actor._rig_sides[i]
		var wrist: Basis = actor._part.Body.basis * side.upper.basis * side.lower.basis * side.hand.basis
		var grip := wrist * Basis(Vector3.BACK, -.58 * s)
		# Aim at the padded part of the paw. The crew's palm target was
		# authored for smaller mitts, so allow room for Bramble's pads.
		var palm: Vector3 = actor._palms[i]
		var hip := _origin[_bones.Hip]
		var local := body.transposed() * (palm - hip)
		local.x = s * maxf(.086, s * local.x)
		var front_clearance := .067 + .245 * sqrt(maxf(.0, 1. - pow(local.x / .287, 2.)))
		var chest := smoothstep(-.16, -.02, local.y) * (1. - smoothstep(.46, .59, local.y))
		local.z = lerpf(local.z, maxf(local.z, front_clearance), chest)
		palm = hip + body * local
		target = target.lerp(palm - grip * Vector3(.066 * s, -.103, .019), reach)
		pad = pad.slerp(grip, reach)
	if gallop > .0:
		var contact := _stride(actor._gait, s, true)
		target = target.lerp(_grounded(actor, contact) + Vector3.UP * PAD_HEIGHT, gallop)
		target.z += .24 * sin(PI * gallop)
		var catch_angle := lerpf(3., -9.2, smoothstep(.22, .5, contact.z))
		pad = pad.slerp(Basis.from_euler(Vector3(-.13 + catch_angle * contact.y, .0, -.48 * s)), gallop)
	var tuck := smoothstep(.12, .78, float(actor._knockout))
	target = target.lerp(_origin[_bones.Hip] + body * Vector3(.299 * s, .144, .273), tuck)
	pad = pad.slerp(body * Basis.from_euler(Vector3(-.16, .0, -.56 * s)), tuck)
	var pole := Vector3(s * (.56 + .86 * gallop + .54 * reach - .32 * sit), .0, -1.)
	var constraint := maxf(maxf(reach, tuck), maxf(sit, gallop))
	_bend(chain.Upperarm, chain.Forearm, chain.Hand, target, pole, pad, constraint, upper, lower)


# A worker walks at up to 2.39 m/s and chases at 2.85 m/s or faster.
# Blend the whole body before reaching for props again on arrival.
func advance(speed: float, dt: float, waving: bool, sit: float, turn: float) -> void:
	_greeting = _greeting + dt if waving else .0
	gallop = move_toward(gallop, smoothstep(2.48, 2.83, speed), dt * 5.5)
	# The legs can change gait in one step. The tip takes several steps
	# to pay out the curl and a little longer to gather it on stopping.
	var trail := smoothstep(2.42, 3.21, speed)
	_extension = move_toward(_extension, trail, dt / (1.04 if trail > _extension else 1.36))
	_wrap = move_toward(_wrap, sit, dt / (1.37 if sit >= _wrap else .54))
	_tail_move = lerpf(_tail_move, smoothstep(.12, 1.68, speed), 1. - exp(-4.1 * dt))
	_stride_phase += dt * (3.8 + 1.16 * minf(speed, 5.5))
	_bound_phase += dt * 9. * _tail_move
	_incline = lerpf(_incline, _tail_grade, 1. - exp(-15. * dt))
	# Analytic damped spring. Preserve lateral momentum through a turn.
	var target := -.46 * turn
	var offset := _swing - target
	var wave := 6. * dt
	var drag := exp(-4.2 * dt)
	var v := (_swing_speed + 4.2 * offset) / 6.
	_swing = target + drag * (offset * cos(wave) + v * sin(wave))
	_swing_speed = drag * 6. * (v * cos(wave) - offset * sin(wave)) - 4.2 * (_swing - target)


func pose(actor) -> void:
	var gait: Gait = actor._gait
	var sit: float = actor._sit
	_paws = smoothstep(.28, .94, sit)
	var phase := TAU * gait._cycle
	var torso: Transform3D = actor._part.Body.transform
	var body := torso.basis.slerp(Basis(Vector3.RIGHT, .655 + .26 * sin(PI * sit)), sit)
	var hip := torso.origin + Vector3.UP * .084
	# Leave room under the ribs for the folded thighs.
	hip = hip.lerp(Vector3(.0, SEAT + .154, -.123), sit)
	hip.z += .02 * sin(PI * sit)
	hip = hip.lerp(Vector3(.014 * gait.turn, .429 - .057 * cos(phase), -.189 - .021 * sin(phase)), gallop)
	var pitch := 1.49 - .21 * cos(phase)
	body = body.slerp(Basis.from_euler(Vector3(pitch, -.085 * gait.turn, .054 * sin(phase))), gallop)
	_turn(_bones.Hip, body)
	_origin[_bones.Hip] = hip
	skeleton.set_bone_pose_position(_bones.Hip, _rest[_bones.BoneRoot].basis.transposed() * hip)
	_turn(_bones.Pelvis, Basis(Vector3.UP, .31 * sit) * Basis(Vector3.RIGHT, .48 * gallop + .18 * sit))
	for joint in [_bones.Waist, _bones.Spine01, _bones.Spine02]:
		_turn(joint, body)
	var look: Basis = torso.basis * actor._part.Head.basis
	look = look.slerp(Basis.from_euler(Vector3(-.075 + .063 * sin(phase), -.18 * gait.turn, .0)), gallop)
	# Share the reach across the neck to clear the ruff on a bound.
	_offset_joint(_bones.NeckTwist01, body.slerp(look, lerpf(.36, .50, gallop)), Vector3(.0, .045, .055) * gallop)
	_offset_joint(_bones.NeckTwist02, body.slerp(look, lerpf(.66, .77, gallop)), Vector3(.0, .031, .040) * gallop)
	_turn(_bones.Head, look)
	head.transform = Transform3D(look, _origin[_bones.Head])
	_chest.transform = Transform3D(body, _origin[_bones.Spine02])
	for i in 2:
		var s := -1. if i == 0 else 1.
		_hind(actor, i, s, sit)
		_front(actor, i, s, sit, body)
		var chain := _sides[i]
		var ear := .043 * gait.bounce + .057 * sin(actor._age * 2.8)
		if actor.agent_accessory == Wardrobe.BERET: ear -= .33
		_turn(chain.Ear, look * Basis(Vector3.BACK, s * ear))
		var fan := .062 * sin(3.28 * actor._age + .4 * s) - .07 * gait.bounce - .11 * gallop
		_turn(chain.Cheek, look * Basis.from_euler(Vector3(.0, s * fan, .47 * s * fan)))
		var flick := .08 * sin(3.28 * actor._age - .71) + .085 * gait.swing + .08 * gallop * cos(phase)
		_turn(chain.Fringe, look * Basis.from_euler(Vector3(flick, s * fan, s * flick)))
	var open := Vector2(actor._rig_sides[0].eye.scale.y, actor._rig_sides[1].eye.scale.y)
	coat.set_instance_shader_parameter(&"blink", (Vector2.ONE - open) / .948)
	# The forelock lifts on the rebound. The tip lags behind the base,
	# streaming away from the face at speed and settling back in stages.
	for j in _tuft.size():
		var flex := .4 + .24 * j
		var lift := .063 * sin(actor._age * 3.24 - .4 * j)
		lift += .104 * gait.move * sin(2. * phase - .5 * j) * (1. - gallop)
		lift += gallop * (-.14 + .183 * cos(phase - .43 * j))
		var bend := .066 * sin(actor._age * 2.31 - .34 * j) - .18 * gait.turn + .071 * gait.swing
		var motion := Basis.from_euler(Vector3(lift, bend, -.6 * bend) * flex)
		if actor.agent_accessory == Wardrobe.BERET:
			motion = motion.slerp(Basis(Vector3.RIGHT, -.17 - .075 * j), .8)
		_turn(_tuft[j], look * motion)
	coat.set_blend_shape_value(0, _paws)
	coat.set_blend_shape_value(_seat_fold, smoothstep(.12, .82, sit))
	coat.set_blend_shape_value(_bound_fold, gallop)
	# Probe behind the hips on descents. Blend the grade so a step in the
	# terrain cannot flick the tip or disturb the resting curl.
	_tail_grade = .0
	if _extension > .0:
		_tail_grade = maxf(.0, _grounded(actor, Vector3(.0, .0, -.8)).y / .8)
	_tail_pose(gait, actor._age)


static func _curve(angles: Array, t: float) -> float:
	var last := angles.size() - 1
	var f := t * last
	var j := mini(int(f), last - 1)
	return cubic_interpolate(angles[j], angles[j + 1], angles[maxi(0, j - 1)], angles[mini(last, j + 2)], f - j)


func _tail_pose(gait: Gait, age: float) -> void:
	var fold := smoothstep(.0, 1., _wrap)
	var sweep := .60 * fold - .28 * sin(PI * fold) + .032 * smoothstep(.86, 1., fold)
	var plane := Basis(Vector3.UP, sweep) * Basis(Vector3.BACK, .5 * PI * fold)
	# A hind-paw push travels down the brush over one bound. Let the wave
	# coast to rest when the feet stop and the gait resets its cycle.
	if gait.speed > .8:
		_bound_phase = TAU * gait._cycle
	var drive := _tail_move * smoothstep(.18, .92, _extension)
	var frame := _rotation[_bones.Pelvis]
	for j in _tail.size():
		var t := (j + .5) / _tail.size()
		var arc := _bends[j]
		var wave := _stride_phase - 5.4 * t
		var drift := age * 1.56 - 2.55 * t
		var release := smoothstep(.055 * t, .945 + .055 * t, _extension)
		var curled := .065 * cos(drift) + .029 * _tail_move * sin(wave)
		curled += .253 * smoothstep(.63, 1., t) * sin(age * 2.53 - 4.7 * t)
		var open := (.035 + .06 * t) * sin(wave) + .066 * sin(drift)
		var pulse := sin(_bound_phase + .58 - 6.8 * t)
		open += _incline + drive * pulse * (.17 + .17 * sin(PI * t))
		open += .29 * smoothstep(.68, 1., t) * sin(age * 3.42 - 4.9 * t)
		var pitch := _curve(arc, release) + lerpf(curled, open, release)
		var bend := lerpf(pitch, _resting[j], fold)
		var sway := .17 * sin(drift) + .049 * _tail_move * cos(wave)
		sway += .35 * smoothstep(.05, .44, t) * (1. - release)
		sway += lerpf(-.135 * gait.turn, _swing, smoothstep(.0, .6, t))
		var rise := -.081 * (1. - smoothstep(.01, .27, t)) - .085 * smoothstep(.51, .81, t)
		rise += smoothstep(.9, 1., t) * (.16 + .075 * sin(drift))
		var pivot := Basis(Vector3.UP, sway) * Basis(Vector3.BACK, .066 * cos(drift))
		var base := pivot.slerp(Basis.IDENTITY, fold) * plane
		# Open the loop away from the body before bringing it around the paws.
		bend -= sin(fold * PI) * (.38 + .62 * smoothstep(.12, .73, t))
		var aim := base * Basis(Vector3.RIGHT, bend) * Basis(Vector3.UP, -rise * fold)
		# Parallel transport avoids twisting the skin as the bend changes plane.
		var tangent := frame.z.slerp(aim.z, lerpf(.52, 1., smoothstep(.0, .12, t)))
		frame = Basis(Quaternion(frame.z, tangent)) * frame
		_turn(_tail[j], frame)
