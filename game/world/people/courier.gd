extends RefCounted
## The island's procedural targets drive the same skin as the Blender trip.
## Keep the convex joint meshes for contact queries and draw the continuous
## skinned surface once. Shoes and the morphable head are rigid attachments.
const MODEL = preload("res://world/people/kitt_portal.glb")
const FABRIC = preload("res://world/people/courier.gdshader")
const RUN: Animation = preload("res://world/people/courier_run.tres")
const WAVE: Animation = preload("res://world/people/courier_wave.tres")
enum { BLINK_L, BLINK_R, LIFT_L, LIFT_R, RIGHT, LEFT, UP, DOWN, LAUGH, OOH, FOCUS, WORRY }
enum ClipTrack { LAUGH = 6, BLINK, LIFT_L, LIFT_R }
const BASE = preload("res://world/people/palettes.gd").SWATCHES[0]
const JOINTS := [&"Body", &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR",
	&"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR", &"Head"]
const WEAR := [&"Head", &"Locks", &"LocksFree", &"HatPost", &"FootL", &"FootR"]

var material := ShaderMaterial.new()
var skeleton: Skeleton3D
var suit: MeshInstance3D
var face: MeshInstance3D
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
var _lid_closure := 0.


func _init(root: Node3D, parts: Dictionary) -> void:
	material.shader = FABRIC
	material.set_shader_parameter("portrait", preload("res://world/people/courier_face.png"))
	material.set_shader_parameter("iris_left", preload("res://world/people/courier_left.jpg"))
	material.set_shader_parameter("iris_right", preload("res://world/people/courier_right.jpg"))
	var model: Node3D = MODEL.instantiate()
	root.add_child(model)
	skeleton = model.get_node("Kitt/Skeleton3D")
	suit = skeleton.get_node("Courier")
	suit.material_override = material
	suit.custom_aabb = AABB(Vector3(-.95,-.3,-.65),Vector3(1.9,2.,1.6))
	face = parts.Head
	for key in WEAR:
		parts[key].material_override = material
	for key in JOINTS:
		var node: MeshInstance3D = parts[key]
		if key not in WEAR:
			node.layers = 0
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var i := skeleton.find_bone(key)
		_indices.append(i)
		_bases.append(skeleton.get_bone_global_rest(i).basis)
		_parents.append(_joints.find(node.get_parent()))
		_joints.append(node)
		_poses.append(Transform3D.IDENTITY)


func dress(row: Array) -> void:
	var dyes := PackedVector3Array([Vector3.ONE])
	for i in [1, 4, 7, 8, 11, 6, 0]:
		var c := Color.from_string(row[i],Color.WHITE).srgb_to_linear()
		var base := Color.from_string(BASE[i],Color.WHITE).srgb_to_linear()
		dyes.append(Vector3(c.r/base.r, c.g/base.g, c.b/base.b))
	material.set_shader_parameter("dyes", dyes)


func advance(actor, dt: float) -> void:
	# At frame 11 of Air Mail the left shoe is in mid-stance. Resample the
	# arms at the actual gait phase instead of running a separate clock.
	var gait = actor._gait
	_wave = actor._wave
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
	# The Blender armature is flattened to preserve independent limb scales.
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
	suit.set_blend_shape_value(0,clampf(close,0.,1.))
	suit.set_blend_shape_value(1,clampf(close + .41 * actor._phone,0.,1.))


func expression(actor, blink: float, smile: float, x: float, y: float) -> void:
	var lift: float = .14 * smile + 25. * actor._daily.expression.z
	var laugh := clampf(.76 * smile + .22 * actor._joy,0.,1.)
	var raised := Vector2(lift + .59 * actor._thinking, lift)
	if _wave > .001:
		blink = maxf(blink, _wave * WAVE.blend_shape_track_interpolate(ClipTrack.BLINK,_wave_at))
		laugh = lerpf(laugh, WAVE.blend_shape_track_interpolate(ClipTrack.LAUGH,_wave_at), _wave)
		raised = raised.lerp(Vector2(WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_R,_wave_at),
			WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_L,_wave_at)),_wave)
	if _run > .001:
		laugh = lerpf(laugh, RUN.blend_shape_track_interpolate(ClipTrack.LAUGH,_run_at), _run)
		raised = raised.lerp(Vector2(RUN.blend_shape_track_interpolate(ClipTrack.LIFT_L,_run_at),
			RUN.blend_shape_track_interpolate(ClipTrack.LIFT_R,_run_at)),_run)
	face.set_blend_shape_value(BLINK_L,blink)
	face.set_blend_shape_value(BLINK_R,blink)
	if blink != _lid_closure:
		_lid_closure = blink
		face.set_instance_shader_parameter(&"lid_closure", blink)
	face.set_blend_shape_value(LIFT_L,clampf(raised.x,0.,1.))
	face.set_blend_shape_value(LIFT_R,clampf(raised.y,0.,1.))
	# The pupils and lids share vertices. Limit diagonal travel and ease
	# gaze and squint out as the blink takes over those same loops.
	var openness := (1. - blink) * (1. - blink)
	var gaze := Vector2(x, y).limit_length(.6) * openness
	face.set_blend_shape_value(RIGHT,maxf(gaze.x,0.))
	face.set_blend_shape_value(LEFT,maxf(-gaze.x,0.))
	face.set_blend_shape_value(UP,maxf(gaze.y,0.))
	face.set_blend_shape_value(DOWN,maxf(-gaze.y,0.))
	face.set_blend_shape_value(LAUGH,laugh)
	face.set_blend_shape_value(OOH,.33 * actor._thinking)
	face.set_blend_shape_value(FOCUS,.23 * actor._work * openness)
