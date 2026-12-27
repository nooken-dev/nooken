extends RefCounted
## The existing contact targets also serve installed character plugins.
## Only the imported Mixamo bones carry weights on the visible player.
const SourceRig = preload("res://world/people/kitt_rig.gd")
const MODEL = preload("res://world/people/kitt_portal.glb")
# The fitted FBX measures 1.41 m in rig space. Keep the original joint
# coordinates for animation and bring the cap to 1.78 m in the world.
const WORLD_SCALE := 1.26
const FABRIC = preload("res://world/people/courier.gdshader")
const EYE = preload("res://world/people/kitt_eye.gdshader")
const RUN: Animation = preload("res://world/people/courier_run.tres")
const WAVE: Animation = preload("res://world/people/courier_wave.tres")
enum { BLINK_L, BLINK_R, LIFT_L, LIFT_R, RIGHT, LEFT, UP, DOWN, LAUGH, OOH, FOCUS, WORRY,
	JAW, SWEEP_L, SWEEP_R, SMILE_LID_L, SMILE_LID_R }
enum ClipTrack { LAUGH = 6, BLINK, LIFT_L, LIFT_R }
const JOINTS := [&"Body", &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR",
	&"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR", &"Head"]
const FITTINGS := [&"Locks", &"LocksFree", &"HatPost"]

var material := ShaderMaterial.new()
var skeleton: Skeleton3D
var source: SourceRig
var hands: Array[MeshInstance3D] = []
var eyes: Array[MeshInstance3D] = []
var grip := Vector2.ZERO
var suit: MeshInstance3D
var face: MeshInstance3D
var watch_mount: Node3D
var _phone_bone: int
# Offset of the handset edge from the thumb in the holding hand's bind frame.
var _phone_fit := Transform3D(Basis.from_euler(Vector3(-1.282, -2.21, .008)), Vector3(.096, .107, -.122))
var _watch_bone: int
var _watch_fit: Transform3D
var _joints: Array[Node3D] = []
var _indices := PackedInt32Array()
var _parents := PackedInt32Array()
var _bases: Array[Basis] = []
var _poses: Array[Transform3D] = []
var _greeting := 0.
var _run_at := 0.
var _wave_at := 0.
var _run := 0.
var _wave := 0.
var _lids := Vector3.INF
var _jaw := .0
var _jaw_follow := 1.


static func dress_layers(rig: Skeleton3D, paint: Material, bounds: AABB) -> void:
	var iris := ShaderMaterial.new()
	iris.shader = EYE
	iris.set_shader_parameter("iris_map", preload("res://world/people/kitt_eyes.png"))
	for layer in rig.get_children():
		if layer is MeshInstance3D:
			layer.material_override = iris if String(layer.name).begins_with("KittEye") else paint
			layer.custom_aabb = bounds
			layer.lod_bias = 3.


func _init(root: Node3D, parts: Dictionary) -> void:
	material.shader = FABRIC
	material.set_shader_parameter("albedo_map", preload("res://world/people/kitt_albedo.jpg"))
	material.set_shader_parameter("normal_map", preload("res://world/people/kitt_normal.jpg"))
	material.set_shader_parameter("expression_map", preload("res://world/people/kitt_expression.png"))
	var model: Node3D = MODEL.instantiate()
	root.add_child(model)
	skeleton = model.get_node("Kitt/Skeleton3D")
	suit = skeleton.get_node("Courier")
	source = SourceRig.new(skeleton)
	dress_layers(skeleton, material, AABB(Vector3(-.95,-.3,-.65),Vector3(1.9,2.,1.6)))
	face = skeleton.get_node("KittFace")
	watch_mount = _watch_mount()
	_phone_bone = skeleton.find_bone("mixamorig_LeftHand")
	hands.assign([skeleton.get_node("KittArmL"), skeleton.get_node("KittArmR")])
	eyes.assign([skeleton.get_node("KittEyeL"), skeleton.get_node("KittEyeR")])
	for key in JOINTS + FITTINGS:
		var node: MeshInstance3D = parts[key]
		node.layers = 0
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if key in FITTINGS: continue
		var i := skeleton.find_bone(key)
		_indices.append(i)
		_bases.append(skeleton.get_bone_global_rest(i).basis)
		_parents.append(_joints.find(node.get_parent()))
		_joints.append(node)
		_poses.append(Transform3D.IDENTITY)


# ForearmL is the left side of the island contact rig, which faces +Z.
# Fit its accessory frame to the visible wrist in the Mixamo rest pose.
func _watch_mount() -> Node3D:
	_watch_bone = skeleton.find_bone("mixamorig_RightForeArm")
	var rest := skeleton.get_bone_global_rest(_watch_bone)
	var wrist := skeleton.get_bone_global_rest(skeleton.find_bone("mixamorig_RightHand")).origin
	var up := wrist.direction_to(rest.origin)
	var side := Vector3.RIGHT.slide(up).normalized().rotated(up, -.18)
	var frame := Basis(side, up, side.cross(up))
	var cuff := wrist + up * .038 - frame.x * .003 - frame.z * .002
	var mount := Node3D.new()
	mount.name = "WatchForearm"
	skeleton.add_child(mount)
	# Preserve the ForearmL accessory offset expected by the watch model.
	var socket := Transform3D(frame, cuff + frame * Vector3(0., .091, .005))
	_watch_fit = rest.affine_inverse() * socket
	mount.transform = socket
	return mount


func advance(actor, dt: float) -> void:
	# At frame 11 of Air Mail the left shoe is in mid-stance. Resample the
	# arms at the actual gait phase instead of running a separate clock.
	var gait = actor._gait
	_wave = actor._wave
	_jaw_follow = 1. - exp(-26. * dt)
	_run = gait.run * maxf(0., 1. - _wave - actor._joy - actor._sleepy - actor._thinking)
	_run_at = RUN.length * fposmod(.625 + gait._cycle, 1.)
	_greeting = _greeting + dt if _wave > .001 else .0
	_wave_at = pingpong(_greeting, WAVE.length)


func arms(i: int, upper: Node3D, lower: Node3D, hand: Node3D) -> void:
	if _run > .001:
		_blend(RUN, _run_at, 3 * (1 - i), _run, upper, lower, hand)
	if _wave > .001:
		_blend(WAVE, _wave_at, 3 * i, _wave, upper, lower, hand)


func _blend(clip: Animation, time: float, first: int, weight: float,
		upper: Node3D, lower: Node3D, hand: Node3D) -> void:
	upper.quaternion = upper.quaternion.slerp(clip.rotation_track_interpolate(first,time),weight).normalized()
	lower.quaternion = lower.quaternion.slerp(clip.rotation_track_interpolate(first+1,time),weight).normalized()
	hand.quaternion = hand.quaternion.slerp(clip.rotation_track_interpolate(first+2,time),weight).normalized()


func pose(actor) -> void:
	# Resolve the island targets, then retarget in the FBX rest frames.
	for i in _joints.size():
		var pose_local := _joints[i].transform
		if _parents[i] >= 0:
			pose_local = _poses[_parents[i]] * pose_local
		_poses[i] = pose_local
		pose_local.basis *= _bases[i]
		skeleton.set_bone_pose(_indices[i], pose_local)
	var close: float = .12 + .78 * actor._gait.run + .34 * actor._gait.move
	close *= 1. - maxf(actor._work, maxf(actor._joy, actor._wave))
	close = lerpf(maxf(close, .31 * actor._pickup), .60, actor._carry)
	grip = Vector2(close, close + .41 * actor._phone).clampf(.0, 1.)
	for side in 2:
		hands[side].set_blend_shape_value(0, grip[side])
	var free := 1. - clampf(actor._work + actor._phone + actor._carry + actor._motion +
		actor._wave + actor._joy + actor._sleepy + actor._thinking + actor._checking +
		actor._stow + actor._remote + actor._sit + actor._knockout, .0, 1.)
	source.apply(actor, grip, free)
	watch_mount.transform = skeleton.get_bone_global_pose(_watch_bone) * _watch_fit
	if actor.hand_socket.visible and not actor._playable:
		var rise := SourceRig.gait_lift(actor._gait)
		var broad := smoothstep(.310, .461, actor.held_size.x)
		var depth: float = -.042 + broad * (.014 - .009 * actor._gait.run)
		var offset := Vector3(.0, .015 + .57 * rise, depth)
		actor.hand_socket.transform = actor.hand_socket.transform.translated_local(offset)
		# Unfold the parcel as the palms open after the pickup.
		var hold := smoothstep(.31, .999, actor._carry - .6 * actor._pickup)
		if hold < 1.: actor.hand_socket.scale *= maxf(.01, hold)
	if actor.phone_socket.visible and not actor._playable:
		# Keep the phone's edge against the thumb throughout the lift.
		var device := skeleton.get_bone_global_pose(_phone_bone) * _phone_fit
		var other: float = actor._joy + actor._wave + actor._sleepy + actor._thinking
		var open := maxf(.01, smoothstep(.16, .79, actor._phone - 3. * other))
		device.origin += device.basis.x * .073 * (1. - open)
		device = device.scaled_local(Vector3.ONE * open)
		actor._part.Phone.transform = device
		actor.phone_socket.transform = actor._model.transform * device


func expression(actor, blink: float, smile: float, x: float, y: float, other_eye := -1.) -> void:
	var lift: float = .14 * smile + 25. * actor._daily.expression.z
	var laugh := clampf(.76 * smile + .22 * actor._joy, 0., 1.)
	var raised := Vector2(lift + .59 * actor._thinking, lift)
	var closed := Vector2(blink, blink if other_eye < .0 else other_eye)
	if _wave > .001:
		closed = closed.maxf(_wave * WAVE.blend_shape_track_interpolate(ClipTrack.BLINK, _wave_at))
		laugh = lerpf(laugh, WAVE.blend_shape_track_interpolate(ClipTrack.LAUGH, _wave_at), _wave)
		raised = raised.lerp(Vector2(WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_R, _wave_at),
			WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_L, _wave_at)), _wave)
	if _run > .001:
		# Keep a small brow movement with the stride. Only a reaction
		# should raise the corners of the mouth or open the jaw.
		raised += .22 * _run * Vector2(RUN.blend_shape_track_interpolate(ClipTrack.LIFT_L, _run_at),
			RUN.blend_shape_track_interpolate(ClipTrack.LIFT_R, _run_at))
	# Keep the pupil on its target while the upper lid passes over it.
	closed.y = maxf(closed.y, .155 * actor._thinking)
	look(closed, smoothstep(.26, .84, smile), Vector2(x, y), raised)
	var purse: float = .51 * actor._thinking
	var focus: float = .12 * _run + .23 * actor._work * (1. - minf(closed.x, closed.y))
	# The lip corners lead the opening. Let the jaw settle after the smile.
	var goal: float = smoothstep(.16, .97, laugh) * (.46 + .54 * actor._joy)
	goal = maxf(goal, .17 * actor._thinking)
	_jaw = lerpf(_jaw, goal, _jaw_follow)
	if absf(_jaw - goal) < .0001: _jaw = goal
	mouth(laugh, purse, focus, .0, _jaw)


func look(closed: Vector2, arch: float, gaze: Vector2, brows: Vector2) -> void:
	closed = closed.clampf(.0, 1.)
	var pose := Vector3(closed.x, closed.y, arch)
	if _lids != pose:
		_lids = pose
		face.set_instance_shader_parameter(&"lids", pose)
		# The midpoint is a sculpted pose on the globe. From there each lid
		# settles into either the relaxed blink or the raised cheek contour.
		for side in 2:
			var t := closed[side]
			var shut := maxf(.0, 2. * t - 1.)
			face.set_blend_shape_value(SWEEP_L + side, 1. - absf(2. * t - 1.))
			face.set_blend_shape_value(BLINK_L + side, shut * (1. - arch))
			face.set_blend_shape_value(SMILE_LID_L + side, shut * arch)
			eyes[side].set_instance_shader_parameter(&"blink", Vector2(t, arch))
			var lid := smoothstep(.993, 1., t)
			eyes[side].set_blend_shape_value(0, lid * (1. - arch))
			eyes[side].set_blend_shape_value(1, lid * arch)
	gaze = gaze.limit_length(.6) * (1. - smoothstep(.58, 1., minf(closed.x, closed.y)))
	for eye in eyes:
		eye.set_instance_shader_parameter(&"gaze", gaze)
	face.set_blend_shape_value(RIGHT, maxf(gaze.x, .0))
	face.set_blend_shape_value(LEFT, maxf(-gaze.x, .0))
	face.set_blend_shape_value(UP, maxf(gaze.y, .0))
	face.set_blend_shape_value(DOWN, maxf(-gaze.y, .0))
	face.set_blend_shape_value(LIFT_L, clampf(brows.x, .0, 1.))
	face.set_blend_shape_value(LIFT_R, clampf(brows.y, .0, 1.))


func mouth(laugh: float, purse: float, focus: float, worry: float, jaw: float) -> void:
	# The lip shapes share corners. The jaw opens independently.
	var weight := 1. / maxf(1., laugh + purse + focus + worry)
	face.set_instance_shader_parameter(&"lips", Vector2(clampf(jaw, .0, 1.), weight * purse))
	face.set_blend_shape_value(LAUGH, weight * laugh)
	face.set_blend_shape_value(OOH, weight * purse)
	face.set_blend_shape_value(FOCUS, weight * focus)
	face.set_blend_shape_value(WORRY, weight * worry)
	face.set_blend_shape_value(JAW, clampf(jaw, .0, 1.))
