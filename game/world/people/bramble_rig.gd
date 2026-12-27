extends RefCounted
## Bramble's imported skin follows the crew's gaze, sole contacts and task targets.
## All distances here are in the unscaled rig, with +Z pointing out of the nose.
const Model := preload("res://world/people/bramble.glb")
const Wardrobe := preload("res://world/people/agent_wardrobe.gd")
const Gait := preload("res://world/people/gait.gd")
const Lids := preload("res://world/people/bramble_eyes.gdshader")
const SEAT := .255
const PAD_HEIGHT := .202
# Angles in the bind frame from sacrum to tip. Roll the curl onto its side
# in stages, leaving the base pointing out of the haunches.
const SEATED_TAIL := [
	Vector3(.38, .63, .23),
	Vector3(.22, .92, .49),
	Vector3(.06, 1.08, .81),
	Vector3(-.04, 1.03, 1.14),
	Vector3(-.10, .72, 1.34),
	Vector3(.06, .34, 1.39),
	Vector3(.18, .24, 1.32),
	Vector3(.35, .15, 1.22),
]
const RUN_PITCH := [.15, .02, -.19, -.46, -.76, -.95, -1.04, -1.06]

var skeleton: Skeleton3D
var head := Node3D.new()
var _chest := Node3D.new()
var _bones := {}
var _rest: Array[Transform3D] = []
var _rotation: Array[Basis] = []
var _origin: PackedVector3Array
var _tail: Array[int] = []
var coat: MeshInstance3D
var _takes := {}
var _tracks := {}
var _greeting := .0
var _tuft: Array[int] = []
var _sides: Array[Dictionary] = []
var gallop := .0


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
	for i in 8:
		_tail.append(_bones["Tail%02d" % (i + 1)])
	for i in 4:
		_tuft.append(_bones["Tuft%02d" % (i + 1)])
	# The imported armature names the character's own left side L (+X).
	coat = skeleton.get_node("Coat")
	var material := coat.mesh.surface_get_material(0) as StandardMaterial3D
	var skin := ShaderMaterial.new()
	skin.shader = Lids
	skin.set_shader_parameter(&"portrait", material.albedo_texture)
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
			item.position = Vector3(.012, -.046, .003)
			item.scale = Vector3.ONE * .90
			item.rotation.z = -.13


func _span(a: int, b: int) -> Vector3:
	return _rest[b].origin - _rest[a].origin


func _pivot(i: int) -> Vector3:
	var parent := skeleton.get_bone_parent(i)
	return _origin[parent] + _rotation[parent] * _span(parent, i)


# Convert an absolute rotation from bind space back through the parent's roll.
# Only the pelvis translates. Each subsequent pivot stays on its parent.
func _turn(i: int, basis: Basis) -> void:
	var parent := skeleton.get_bone_parent(i)
	var inverse := (_rotation[parent] * _rest[parent].basis).transposed()
	_origin[i] = _pivot(i)
	_rotation[i] = basis
	skeleton.set_bone_pose_rotation(i, (inverse * basis * _rest[i].basis).get_rotation_quaternion())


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
func _stride(actor, side: float, front: bool) -> Vector3:
	var gait: Gait = actor._gait
	var stride := gait.speed / gait.cadence
	var duty := minf(.31, .337 / maxf(.001, stride))
	var phase := fposmod(gait._cycle - (.49 if front else .0) - side * .055 + duty * .5, 1.)
	var offset := stride * (duty * .5 - phase)
	var lift := .0
	if phase >= duty:
		var t := (phase - duty) / (1. - duty)
		offset = stride * duty * (smoothstep(.0, 1., t) - .5)
		offset -= stride * (1. - duty) * (t * pow(1. - t, 9.) - (1. - t) * pow(t, 9.))
		lift = (.158 if front else .134) * pow(sin(t * PI), 2.)
	var point := Vector3(side * (.193 if front else .154), lift, offset + (.198 if front else -.196))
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
		var contact := _stride(actor, s, false)
		target = target.lerp(contact + Vector3.UP * .11, gallop)
		pad = pad.slerp(Basis(Vector3.RIGHT, 2.6 * contact.y), gallop)
	if sit > .0:
		target = target.lerp(Vector3(.269 * s, SEAT + .11, .14), sit)
		pad = pad.slerp(Basis(Vector3.UP, s * .31), sit)
	if actor._field and actor._field.dangle > .0:
		var shoe: Node3D = actor._part.FootL if i == 0 else actor._part.FootR
		var hanging: Vector3 = actor._rig.to_local(shoe.global_position)
		target = target.lerp(hanging, actor._field.dangle)
	var knee := Vector3(s * (.17 + .56 * sit), sit, 1.)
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
		var at := (gait._cycle + .5) * clip.length * .5
		q = q.slerp(_sample(&"Walk", bone, at), gait.move)
	if actor._wave > .0:
		q = q.slerp(_sample(&"Wave", bone, 2.63 + 1.21 * _greeting), actor._wave)
	return _rest[skeleton.get_bone_parent(bone)].basis * Basis(q) * _rest[bone].basis.transposed()


func _front(actor, i: int, s: float, sit: float, body: Basis) -> void:
	var chain := _sides[i]
	var collar := body * _arm_motion(actor, chain.Clavicle)
	_turn(chain.Clavicle, collar.slerp(body, maxf(sit, gallop)))
	# Allow for the width of the haunches, especially on the backswing.
	var spread := Basis(Vector3.BACK, s * .359 * (1. - .54 * actor._wave))
	var upper := collar * spread * _arm_motion(actor, chain.Upperarm)
	var lower := upper * _arm_motion(actor, chain.Forearm)
	var pad := lower * _arm_motion(actor, chain.Hand)
	var target := _pivot(chain.Upperarm) + upper * _span(chain.Upperarm, chain.Forearm)
	target += lower * _span(chain.Forearm, chain.Hand)
	var reach: float = maxf(actor._remote, maxf(actor._carry, actor._phone))
	reach = maxf(reach, maxf(actor._thinking, actor._sleepy))
	reach = maxf(reach, actor._joy)
	if actor._field: reach = maxf(reach, actor._field.amount[i])
	if sit > .0:
		target = target.lerp(Vector3(.126 * s, SEAT + PAD_HEIGHT, .31), sit)
		pad = pad.slerp(Basis.from_euler(Vector3(-.23, .0, -.50 * s)), sit)
	if reach > .0:
		var side = actor._rig_sides[i]
		var wrist: Basis = actor._part.Body.basis * side.upper.basis * side.lower.basis * side.hand.basis
		# The Tripo paws extend farther past the wrist than the crew mitts.
		target = target.lerp(actor._palms[i] + wrist.y * .079, reach)
		pad = pad.slerp(wrist * Basis(Vector3.BACK, -.58 * s), reach)
	if gallop > .0:
		var contact := _stride(actor, s, true)
		target = target.lerp(contact + Vector3.UP * PAD_HEIGHT, gallop)
		pad = pad.slerp(Basis.from_euler(Vector3(-.13 + 2.8 * contact.y, .0, -.48 * s)), gallop)
	var pole := Vector3(s * (.48 - .29 * gallop), .0, -1.)
	_bend(chain.Upperarm, chain.Forearm, chain.Hand, target, pole, pad, maxf(reach, maxf(sit, gallop)), upper, lower)


# A worker walks at up to 2.39 m/s and chases at 2.85 m/s or faster.
# Blend the whole body before reaching for props again on arrival.
func advance(speed: float, dt: float, waving: bool) -> void:
	_greeting = _greeting + dt if waving else .0
	gallop = move_toward(gallop, smoothstep(2.48, 2.83, speed), dt * 5.5)


func pose(actor) -> void:
	var gait: Gait = actor._gait
	var sit: float = actor._sit
	var phase := TAU * gait._cycle
	var torso: Transform3D = actor._part.Body.transform
	var body := torso.basis.slerp(Basis(Vector3.RIGHT, .53), sit)
	var hip := torso.origin + Vector3.UP * .084
	hip = hip.lerp(Vector3(.0, SEAT + .102, .015), sit)
	hip = hip.lerp(Vector3(.014 * gait.turn, .429 - .057 * cos(phase), -.194), gallop)
	var pitch := 1.52 - .26 * cos(phase)
	body = body.slerp(Basis.from_euler(Vector3(pitch, -.085 * gait.turn, .054 * sin(phase))), gallop)
	_turn(_bones.Hip, body)
	_origin[_bones.Hip] = hip
	skeleton.set_bone_pose_position(_bones.Hip, _rest[_bones.BoneRoot].basis.transposed() * hip)
	_turn(_bones.Pelvis, Basis(Vector3.UP, .36 * sit) * Basis(Vector3.RIGHT, .31 * gallop + .42 * sit))
	for joint in [_bones.Waist, _bones.Spine01, _bones.Spine02]:
		_turn(joint, body)
	var look: Basis = torso.basis * actor._part.Head.basis
	look = look.slerp(Basis.from_euler(Vector3(-.075 + .063 * sin(phase), -.18 * gait.turn, .0)), gallop)
	_turn(_bones.NeckTwist01, body.slerp(look, .36))
	_turn(_bones.NeckTwist02, body.slerp(look, .66))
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
			motion = Basis(Vector3.RIGHT, -1.04 - .36 * j)
		_turn(_tuft[j], look * motion)
	_tail_pose(gait, actor._age, phase, sit)


func _tail_pose(gait: Gait, age: float, phase: float, sit: float) -> void:
	for j in _tail.size():
		# Ease the phase lag at the tightly folded tip so the inner fur
		# follows the last bend as a single lock.
		var along := 1. - pow(1. - j / 7., 1.55)
		var flex := smoothstep(.0, .73, along)
		var drift := age * 2.16 - 1.45 * along
		var beat := phase - 2.8 * along
		var sway := .34 * sin(drift) + gait.move * .17 * cos(beat) - .37 * gait.turn
		var pitch := -.07 - .23 * flex + .052 * sin(drift + .7)
		pitch += .068 * gait.move * sin(2. * phase - 3.7 * along)
		pitch = lerpf(pitch, RUN_PITCH[j] + (.11 + .21 * along) * cos(beat), gallop)
		var bank := .09 * cos(drift) + .19 * gait.turn
		var pivot := Basis.from_euler(Vector3(pitch, sway, bank))
		var tuck: Vector3 = SEATED_TAIL[j]
		tuck.y += (.01 + .065 * along) * sin(drift)
		_turn(_tail[j], pivot.slerp(Basis.from_euler(tuck), sit))
