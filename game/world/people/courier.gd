extends RefCounted
## The existing contact targets also serve installed character plugins.
## Only the imported Red Cap bones carry weights on the visible player.
const Idle = preload("res://world/people/kitt_idle.gd")
const SourceRig = preload("res://world/people/kitt_rig.gd")
const MODEL = preload("res://world/people/kitt_portal.glb")
# The fitted model measures 1.41 m in rig space. Keep the original joint
# coordinates for animation and bring the cap to 1.78 m in the world.
const WORLD_SCALE := 1.26
const RUN: Animation = preload("res://world/people/courier_run.tres")
const WAVE: Animation = preload("res://world/people/courier_wave.tres")
# The sculpt has paired shapes in anatomical L/R order. The island's
# targets are labelled from the viewer's left to right.
enum { JAW = 0, OOH = 2, LAUGH = 6, WORRY = 8, BLINK_L = 12, BLINK_R, SMILE_LID_L,
	SMILE_LID_R, LIFT_L, LIFT_R, KNIT_L, KNIT_R, CHEEK = 22, LEFT = 26, RIGHT, UP, DOWN, FOCUS = 30, GASP = 34, LOCKS = 36 }
enum ClipTrack { LAUGH = 6, BLINK, LIFT_L, LIFT_R }
const JOINTS := [&"Body", &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR",
	&"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR", &"Head"]
const FITTINGS := [&"Locks", &"LocksFree", &"HatPost"]

var idle := Idle.new()
var curls := Vector3.ZERO
var _last_pitch := .0
var _last_yaw := .0
var _last_speed := .0
var _follow := .0
var skeleton: Skeleton3D
var source: SourceRig
var limbs: MeshInstance3D
var grip := Vector2.ZERO
var suit: MeshInstance3D
var face: MeshInstance3D
var watch_mount: Node3D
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


static func dress_layers(rig: Skeleton3D, bounds: AABB) -> void:
	for layer in rig.get_children():
		if layer is MeshInstance3D:
			layer.custom_aabb = bounds
			layer.lod_bias = 3.


func _init(root: Node3D, parts: Dictionary) -> void:
	var model: Node3D = MODEL.instantiate()
	root.add_child(model)
	skeleton = model.get_node("Kitt/Skeleton3D")
	suit = skeleton.get_node("Courier")
	source = SourceRig.new(skeleton)
	dress_layers(skeleton, AABB(Vector3(-.95,-.3,-.65),Vector3(1.9,2.,1.6)))
	face = skeleton.get_node("KittFace")
	watch_mount = _watch_mount()
	limbs = skeleton.get_node("Limbs")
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
# Fit its accessory frame to the visible wrist in the Red Cap rest pose.
func _watch_mount() -> Node3D:
	_watch_bone = skeleton.find_bone("Red_Forearm_R")
	var rest := skeleton.get_bone_global_rest(_watch_bone)
	var wrist := skeleton.get_bone_global_rest(skeleton.find_bone("Red_Hand_R")).origin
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
	_follow = 1. - exp(-dt * 34.)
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
	# Resolve the island targets, then retarget in the imported rest frames.
	for i in _joints.size():
		var pose_local := _joints[i].transform
		if _parents[i] >= 0:
			pose_local = _poses[_parents[i]] * pose_local
		_poses[i] = pose_local
		pose_local.basis *= _bases[i]
		skeleton.set_bone_pose(_indices[i], pose_local)
	var close: float = .12 + .78 * actor._gait.run + .34 * actor._gait.move
	close *= 1. - maxf(actor._work, maxf(actor._joy, actor._wave))
	close = maxf(close, .6 * actor._carry + .31 * actor._pickup)
	grip = Vector2(close, close + .41 * actor._phone).clampf(.0, 1.)
	var free := 1. - clampf(actor._work + actor._phone + actor._carry + actor._motion +
		actor._wave + actor._joy + actor._sleepy + actor._thinking + actor._checking +
		actor._stow + actor._remote + actor._sit + actor._knockout, .0, 1.)
	source.apply(actor, grip, actor._gait, free, actor._sit)
	_hair(actor)
	sleeves(skeleton, suit, limbs)
	watch_mount.transform = skeleton.get_bone_global_pose(_watch_bone) * _watch_fit


# Each footfall lifts the side locks. The longer tips follow the first
# bend, and head turns pull the fringe sideways before it settles back.
func _hair(actor) -> void:
	var gait = actor._gait
	var phase: float = TAU * gait._cycle
	var neck: Vector3 = actor._part.Head.rotation
	if _follow == .0:
		_last_pitch = neck.x
		_last_yaw = neck.y
		_last_speed = gait.speed
	var lift: float = (.27 + .54 * gait.run) * gait.move
	var bounce := -cos(2. * phase - PI * gait.run) * lift
	var drag: float = .12 * (_last_speed - gait.speed) + 2.1 * (neck.x - _last_pitch)
	var turn: float = .47 * gait.turn + 2.6 * (neck.y - _last_yaw)
	_last_pitch = lerpf(_last_pitch, neck.x, _follow * .48)
	_last_yaw = lerpf(_last_yaw, neck.y, _follow * .48)
	_last_speed = lerpf(_last_speed, gait.speed, _follow * .42)
	var sway: float = (.22 + .33 * gait.run) * gait.move * sin(phase - .38)
	var loose := Vector3(bounce + drag, .77 * curls.x + .36 * lift * sin(2. * phase), sway + turn)
	curls = curls.lerp(loose.clampf(-1., 1.), _follow)
	for i in 3:
		face.set_blend_shape_value(LOCKS + i * 2, maxf(.0, curls[i]))
		face.set_blend_shape_value(LOCKS + i * 2 + 1, maxf(.0, -curls[i]))


# Use the actual upper arm direction, including manual and IK poses. These
# curves match the four Blender drivers, independent of gait or clip time.
static func sleeves(rig: Skeleton3D, shirt: MeshInstance3D, arms_mesh: MeshInstance3D) -> void:
	for i in 2:
		var b := rig.find_bone(&"Red_Upper_arm_L" if i == 0 else &"Red_Upper_arm_R")
		var d := rig.get_bone_global_pose(b).basis.y.normalized()
		var x := absf(d.x)
		var z := absf(d.z)
		var lateral := smoothstep(-.56, -.01, d.y) * smoothstep(.54, .925, x) * (1. - smoothstep(.12, .39, z))
		var forward := smoothstep(-.54, -.015, d.y) * smoothstep(.59, .745, x) \
			* (1. - smoothstep(.53, .74, z)) * smoothstep(.14, .24, z)
		var lift := maxf(lateral, forward)
		shirt.set_blend_shape_value(i, lift)
		shirt.set_blend_shape_value(i + 2, lift * smoothstep(.0, .31, d.y) * smoothstep(.19, .33, z))
		arms_mesh.set_blend_shape_value(i, lift)
		# Hip-local flexion keeps the hem clear of the knee without
		# lifting the opposite side or responding to a torso turn.
		var thigh := rig.find_bone(&"Red_Thigh_L" if i == 0 else &"Red_Thigh_R")
		var shin := rig.find_bone(&"Red_Shin_L" if i == 0 else &"Red_Shin_R")
		var leg := rig.get_bone_pose(thigh).basis * rig.get_bone_rest(shin).origin
		shirt.set_blend_shape_value(10 + i, smoothstep(.84, 1.83, atan2(leg.z, -leg.y)))


func expression(actor, blink: float, smile: float, x: float, y: float, other_eye := -1.) -> void:
	var lift: float = .14 * smile + 25. * actor._daily.expression.z
	var laugh := clampf(.76 * smile + .22 * actor._joy, 0., 1.)
	var raised := Vector2(lift + .59 * actor._thinking, lift)
	var closed := Vector2(blink, blink if other_eye < .0 else other_eye)
	raised += idle.brows
	closed = closed.maxf(smoothstep(.28, .9, idle.stretch))
	smile = maxf(smile, .84 * idle.ease)
	laugh = maxf(laugh, .26 * idle.ease)
	if _wave > .001:
		closed = closed.maxf(_wave * WAVE.blend_shape_track_interpolate(ClipTrack.BLINK, _wave_at))
		laugh = lerpf(laugh, WAVE.blend_shape_track_interpolate(ClipTrack.LAUGH, _wave_at), _wave)
		raised = raised.lerp(Vector2(WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_R, _wave_at),
			WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_L, _wave_at)), _wave)
	# A determined look on the push, easing off as the front foot comes through.
	var effort := smoothstep(.15, .96, _run)
	var push := .5 + .5 * cos(2. * TAU * actor._gait._cycle - .37)
	face.set_blend_shape_value(KNIT_L, effort * (.38 + .21 * push))
	face.set_blend_shape_value(KNIT_R, effort * (.27 + .18 * push))
	if _run > .001:
		raised += .22 * _run * Vector2(RUN.blend_shape_track_interpolate(ClipTrack.LIFT_L, _run_at),
			RUN.blend_shape_track_interpolate(ClipTrack.LIFT_R, _run_at))
	# Keep the pupil on its target while the upper lid passes over it.
	closed.y = maxf(closed.y, .155 * actor._thinking)
	look(closed, smoothstep(.26, .84, smile), Vector2(x, y) + idle.eyes, raised)
	# Use the continuous lip rim for surprise. Stacking pucker and jaw
	# opening folds the corners inward and pulls the chin out of shape.
	face.set_blend_shape_value(GASP, .45 * idle.wonder)
	var purse: float = .29 * actor._thinking
	var focus: float = .35 * idle.study + (.24 + .16 * push) * effort + .23 * actor._work * (1. - minf(closed.x, closed.y))
	# The lip corners lead the opening. Let the jaw settle after the smile.
	var goal: float = smoothstep(.16, .97, laugh) * (.46 + .54 * actor._joy)
	_jaw = lerpf(_jaw, goal, _jaw_follow)
	if absf(_jaw - goal) < .0001: _jaw = goal
	mouth(laugh, purse, focus, .36 * idle.study, _jaw)


func look(closed: Vector2, arch: float, gaze: Vector2, brows: Vector2) -> void:
	closed = closed.clampf(.0, 1.)
	var pose := Vector3(closed.x, closed.y, arch)
	if _lids != pose:
		_lids = pose
		for side in 2:
			var t := closed[side]
			face.set_blend_shape_value(BLINK_L + side, t * (1. - arch))
			face.set_blend_shape_value(SMILE_LID_L + side, t * arch)
	gaze = gaze.limit_length(.6) * (1. - smoothstep(.58, 1., minf(closed.x, closed.y)))
	face.set_blend_shape_value(RIGHT, maxf(gaze.x, .0))
	face.set_blend_shape_value(LEFT, maxf(-gaze.x, .0))
	face.set_blend_shape_value(UP, maxf(gaze.y, .0))
	face.set_blend_shape_value(DOWN, maxf(-gaze.y, .0))
	face.set_blend_shape_value(LIFT_L, clampf(brows.x, .0, 1.))
	face.set_blend_shape_value(LIFT_R, clampf(brows.y, .0, 1.))


func mouth(laugh: float, purse: float, focus: float, worry: float, jaw: float) -> void:
	# The lip shapes share corners. The jaw opens independently.
	var weight := 1. / maxf(1., laugh + purse + focus + worry)
	for side in 2:
		face.set_blend_shape_value(LAUGH + side, weight * laugh)
		face.set_blend_shape_value(WORRY + side, weight * worry)
		face.set_blend_shape_value(CHEEK + side, .38 * weight * laugh)
		face.set_blend_shape_value(FOCUS + side, weight * focus * (1. - _lids[side]))
	face.set_blend_shape_value(OOH, weight * purse)
	face.set_blend_shape_value(JAW, clampf(jaw, .0, 1.))
