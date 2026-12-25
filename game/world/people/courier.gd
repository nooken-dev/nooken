extends RefCounted
## Both play and travel use the same skinned bearcat. The small, hidden joint
## meshes in player.glb are contact surfaces for hands, terrain and clearance.
const Secondary = preload("res://world/people/bearcat_motion.gd")
const MODEL = preload("res://world/people/kitt_portal.glb")
const FABRIC = preload("res://world/people/courier.gdshader")
const Gallop = preload("res://world/people/bearcat_run.gd")
const WAVE: Animation = preload("res://world/people/courier_wave.tres")
enum { BLINK_L, BLINK_R, LIFT_L, LIFT_R, RIGHT, LEFT, UP, DOWN, LAUGH, OOH, FOCUS, WORRY, BLINK_ARC, CHEER }
enum Paw { GRIP_L, GRIP_R, FAN_L, FAN_R, FOLD_L, STRIDE_L, FOLD_R, STRIDE_R, SEAT, BOUND }
enum ClipTrack { LAUGH = 6, BLINK, LIFT_L, LIFT_R }
const JOINTS := [&"Body", &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR",
	&"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR", &"Head"]

var material := ShaderMaterial.new()
var skeleton: Skeleton3D
var suit: MeshInstance3D
var face: MeshInstance3D
var typing_pad := PackedVector3Array()
var _secondary: Secondary
var _joints: Array[Node3D] = []
var _indices := PackedInt32Array()
var _parents := PackedInt32Array()
var _bases: Array[Basis] = []
var _poses: Array[Transform3D] = []
var _greeting := 0.
var gallop := Gallop.new()
var _wave_at := 0.
var _wave := 0.


func _init(root: Node3D, parts: Dictionary) -> void:
	material.shader = FABRIC
	material.set_shader_parameter("coat", preload("res://world/people/kitt.png"))
	var model: Node3D = MODEL.instantiate()
	root.add_child(model)
	skeleton = model.get_node("Kitt/Skeleton3D")
	suit = skeleton.get_node("Courier")
	face = skeleton.get_node("Face")
	for mesh: MeshInstance3D in [suit, face]:
		mesh.material_override = material
		mesh.lod_bias = 3.
		mesh.custom_aabb = AABB(Vector3(-1.9, -.3, -2.4), Vector3(3.8, 2.5, 3.55))
	_secondary = Secondary.new(skeleton)
	# Sample the paw in wrist space at the keyboard's typing angle.
	var down := Basis(Vector3.RIGHT, -.83).transposed() * Vector3.DOWN
	for key in [&"HandL", &"HandR"]:
		var paw: MeshInstance3D = parts[key]
		var pad := Vector3.ZERO
		for v: Vector3 in paw.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			if v.dot(down) > pad.dot(down): pad = v
		typing_pad.append(pad)
	for key in JOINTS:
		var node: MeshInstance3D = parts[key]
		node.layers = 0
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var i := skeleton.find_bone(key)
		_indices.append(i)
		_bases.append(skeleton.get_bone_global_rest(i).basis)
		_parents.append(_joints.find(node.get_parent()))
		_joints.append(node)
		_poses.append(Transform3D.IDENTITY)


func advance(actor, pose_dt: float, dt: float, running: bool) -> void:
	gallop.advance(actor, running, dt)
	_secondary.advance(actor, dt)
	_wave = actor._wave
	_greeting = _greeting + pose_dt if _wave > .001 else .0
	_wave_at = pingpong(_greeting, WAVE.length)


func arms(i: int, upper: Node3D, lower: Node3D, hand: Node3D) -> void:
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
	if actor.playable_scene: return
	_secondary.pose(actor)
	# Correct the loss of volume at the knee and hip separately. Sample
	# the joint angles after foot placement, including on steps and slopes.
	for i in 2:
		var leg = actor._gait.feet[i]
		var active: float = (1. - actor._sit) * (1. - gallop.weight)
		var fold := smoothstep(.27, 2.14, leg.calf.rotation.x)
		var lift := smoothstep(.21, 1.475, -leg.thigh.rotation.x)
		suit.set_blend_shape_value(Paw.FOLD_L + 2 * i, active * fold)
		suit.set_blend_shape_value(Paw.STRIDE_L + 2 * i, active * lift)
	suit.set_blend_shape_value(Paw.SEAT, actor._sit)
	suit.set_blend_shape_value(Paw.BOUND, gallop.weight)
	var close: float = .12 + .78 * actor._gait.run + .34 * actor._gait.move
	close *= 1. - gallop.weight
	close *= 1. - maxf(actor._work, maxf(actor._joy, actor._wave))
	close = maxf(close, .6 * actor._carry + .31 * actor._pickup)
	suit.set_blend_shape_value(Paw.GRIP_L, clampf(close, 0., 1.))
	suit.set_blend_shape_value(Paw.GRIP_R, clampf(close + .41 * actor._phone, 0., 1.))
	suit.set_blend_shape_value(Paw.FAN_L, actor._joy)
	suit.set_blend_shape_value(Paw.FAN_R, maxf(actor._joy, .75 * _wave))


func expression(actor, blink: float, smile: float, x: float, y: float) -> void:
	var lift: float = .14 * smile + 25. * actor._daily.expression.z
	var laugh := clampf(.76 * smile + .22 * actor._joy,0.,1.)
	var raised := Vector2(lift + .59 * actor._thinking, lift)
	if _wave > .001:
		blink = maxf(blink, _wave * WAVE.blend_shape_track_interpolate(ClipTrack.BLINK,_wave_at))
		laugh = lerpf(laugh, WAVE.blend_shape_track_interpolate(ClipTrack.LAUGH,_wave_at), _wave)
		raised = raised.lerp(Vector2(WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_L,_wave_at),
			WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_R,_wave_at)),_wave)
	var focus: float = .23 * actor._work
	if gallop.weight > .0:
		laugh = lerpf(laugh, gallop.expression(&"Body/Head:Laugh"), gallop.weight)
		raised = raised.lerp(Vector2(gallop.expression(&"Body/Head:LiftL"),
			gallop.expression(&"Body/Head:LiftR")), gallop.weight)
		focus = lerpf(focus, gallop.expression(&"Body/Head:Focus"), gallop.weight)
	# The upper lid follows the cornea on the way down. Lift the closed
	# crease on a laugh, let it settle into a shallow U during sleep.
	face.set_blend_shape_value(BLINK_ARC, 4. * blink * (1. - blink))
	face.set_blend_shape_value(CHEER, blink * smile)
	face.set_blend_shape_value(BLINK_L,blink)
	face.set_blend_shape_value(BLINK_R,blink)
	face.set_blend_shape_value(LIFT_L,clampf(raised.x,0.,1.))
	face.set_blend_shape_value(LIFT_R,clampf(raised.y,0.,1.))
	x *= 1. - blink
	y *= 1. - blink
	face.set_blend_shape_value(RIGHT,maxf(x,0.))
	face.set_blend_shape_value(LEFT,maxf(-x,0.))
	face.set_blend_shape_value(UP,maxf(y,0.))
	face.set_blend_shape_value(DOWN,maxf(-y,0.))
	face.set_blend_shape_value(LAUGH,laugh)
	face.set_blend_shape_value(OOH,.33 * actor._thinking)
	face.set_blend_shape_value(FOCUS,focus)
