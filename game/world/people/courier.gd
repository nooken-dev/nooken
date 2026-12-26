extends RefCounted
## Both play and travel use the same skinned bearcat. The small, hidden joint
## meshes in player.glb are contact surfaces for hands, terrain and clearance.
const Secondary = preload("res://world/people/bearcat_motion.gd")
const MODEL = preload("res://world/people/kitt_portal.glb")
const FABRIC = preload("res://world/people/courier.gdshader")
const Paws = preload("res://world/people/bearcat_paws.gd")
const Gallop = preload("res://world/people/bearcat_run.gd")
const WAVE: Animation = preload("res://world/people/courier_wave.tres")
enum { BLINK_L, BLINK_R, LIFT_L, LIFT_R, RIGHT, LEFT, UP, DOWN, LAUGH, OOH, FOCUS, WORRY, BLINK_ARC, CHEER, SNIFF, FACE_BOUND }
enum Paw { GRIP_L, GRIP_R, FAN_L, FAN_R, FOLD_L, STRIDE_L, FOLD_R, STRIDE_R, SEAT, BOUND }
const RUN_SHAPES := [&"Courier:Catch", &"Courier:Gather", &"Courier:Drive", &"Courier:Reach"]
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
var _resting: Array[PackedVector3Array] = []
var _supports := PackedInt32Array()
var _greeting := 0.
var gallop := Gallop.new()
var paws: Array[Paws] = [Paws.new(), Paws.new()]
var _wave_at := 0.
var _wave := 0.
var _listen := .0
var _dart := .0
var _sniff := .0
var _ear := .0
var _alert := .0
var _refocus := .0


# In the skin's bind pose the forepaws clear the haunches. The attachment
# rig and rigid ZIP models use hanging arms. Convert between those frames
# once, including the offset of each wrist and elbow about the shoulder.
static func controller_rest(rig: Skeleton3D, key: StringName) -> Transform3D:
	var rest := rig.get_bone_global_rest(rig.find_bone(key))
	if key in [&"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR"]:
		var side := String(key).right(1)
		var shoulder := rig.get_bone_global_rest(rig.find_bone("Arm" + side)).origin
		var direction := rig.get_bone_global_rest(rig.find_bone("Forearm" + side)).origin - shoulder
		var align := Basis(Vector3.BACK, -atan2(direction.x, -direction.y))
		rest.origin = shoulder + align * (rest.origin - shoulder)
		rest.basis = align * rest.basis
	return rest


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
	_secondary = Secondary.new(skeleton, Gallop.CLIP.get_meta(&"volume_joints"),
		Gallop.CLIP.get_meta(&"tail_support"))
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
		_bases.append(controller_rest(skeleton, key).basis)
		_parents.append(_joints.find(node.get_parent()))
		_joints.append(node)
		_poses.append(Transform3D.IDENTITY)


func advance(actor, pose_dt: float, dt: float, running: bool) -> void:
	gallop.advance(actor, running, dt)
	_secondary.advance(actor, dt)
	_wave = actor._wave
	_greeting = _greeting + pose_dt if _wave > .001 else .0
	_wave_at = fposmod(_greeting, WAVE.length)
	_attention(actor, pose_dt)


# An idle scout catches a scent. One ear leads the eyes, the muzzle
# follows, then a pair of short sniffs and a longer look. Release the
# pose whenever there is a real point of interest or a job for the paws.
func _attention(actor, dt: float) -> void:
	var free: float = 1. - clampf(actor._wave + actor._joy + actor._thinking + actor._sleepy
		+ actor._work + actor._carry + actor._phone + actor._checking + actor._motion
		+ actor._interest + actor._gait.move + actor._knockout, .0, 1.)
	if actor._daily.active: free = .0
	# Let the head return to centre before resuming a scent cue.
	_refocus = .74 if actor._interest > .27 else maxf(.0, _refocus - dt)
	free *= 1. - smoothstep(.0, .26, _refocus)
	_alert = lerpf(_alert, free, 1. - exp(-dt * 16.))
	var t := fposmod(actor._age, 7.63)
	var side := -1. if fposmod(actor._age, 15.26) < 7.63 else 1.
	_ear = _alert * side * smoothstep(.88, 1.04, t) * (1. - smoothstep(2.52, 3.37, t))
	_dart = _alert * side * smoothstep(1.06, 1.14, t) * (1. - smoothstep(2.63, 2.88, t))
	_listen = _alert * side * smoothstep(1.12, 1.58, t) * (1. - smoothstep(2.71, 3.46, t))
	_sniff = smoothstep(1.53, 1.68, t) * (1. - smoothstep(1.68, 1.91, t))
	_sniff += .77 * smoothstep(1.9, 2.02, t) * (1. - smoothstep(2.03, 2.33, t))
	_sniff *= _alert


func look(actor, head: Node3D) -> void:
	if actor.playable_scene: return
	var arc := absf(_dart - _listen)
	var pitch := .082 * arc - .114 * absf(_listen) - .047 * _sniff
	pitch += .056 * smoothstep(.045, .34, absf(actor._eyes.x - actor._glance.x))
	pitch -= .126 * actor._joy + .031 * actor._wave
	var turn: float = .266 * _listen - .048 * actor._thinking
	var cock: float = -.104 * _listen + .041 * actor._checking
	head.basis *= Basis.from_euler(Vector3(pitch, turn, cock))
	head.position += Vector3(.0, .012 * absf(_listen), .019 * _sniff)
	var nod: float = .5 + .5 * sin(2.83 * actor._age - .66)
	head.position += Vector3(-.024, -.009 - .008 * nod, .067) * actor._sleepy
	head.basis *= Basis.from_euler(Vector3(.061 + .029 * nod, .03, .114) * actor._sleepy)


# Bring the hind paws in as Kitt rolls onto the back. Offset the knees
# and let one wrist settle a beat after the other.
func rest(actor) -> void:
	var drop := smoothstep(.05, .94, actor._knockout)
	var breath := sin(actor._age * 2.83)
	for i in 2:
		var side := 2. * i - 1.
		var leg = actor._gait.feet[i]
		var kick := sin(PI * drop)
		var flex := .29 - side * .223 + .009 * breath
		leg.thigh.position.z -= (.022 if i == 0 else .0) * drop
		leg.thigh.rotate_object_local(Vector3.RIGHT, flex * drop - .52 * kick)
		leg.thigh.rotate_object_local(Vector3.BACK, side * .192 * drop)
		leg.calf.rotate_object_local(Vector3.RIGHT, (.71 - .023 * side) * drop)
		leg.shoe.rotate_object_local(Vector3.RIGHT, (-.279 + side * .298) * drop + .33 * kick)
		var paw = actor._rig_sides[i]
		var reach := Basis(Vector3.BACK, side * (1.05 + .23 * kick - .107 * side))
		reach *= Basis(Vector3.RIGHT, 1.088 - .018 * side - 1.1 * kick)
		var bend := Vector3(.265 + .014 * side, -.07 * side, side * (.192 + .08 * breath))
		paw.upper.position += Vector3(.037 * side, -.011, -.015) * drop
		paw.upper.basis = paw.upper.basis.slerp(reach, drop)
		paw.lower.basis = paw.lower.basis.slerp(Basis.from_euler(bend), drop)
		var settle := smoothstep(.21 * i, 1., actor._knockout)
		var palm := Vector3(-.263 + .095 * breath, 1.09 * side, -.37 * side)
		paw.hand.basis = paw.hand.basis.slerp(Basis.from_euler(palm), settle)
	actor._part.Body.rotate_object_local(Vector3.RIGHT, -.067 * drop)
	actor._part.Head.rotate_object_local(Vector3.UP, -.182 * drop)


# A resting bearcat rocks from the heels onto the plume, mane and palms.
# The attachment hulls omit the tail and can overestimate a tilted head.
func resting_bounds(inverse: Transform3D) -> AABB:
	if _supports.is_empty():
		var hulls: Dictionary = Gallop.CLIP.get_meta(&"resting_hulls")
		for joint: StringName in hulls:
			_supports.append(skeleton.find_bone(joint))
			_resting.append(hulls[joint])
	var frame := inverse * skeleton.global_transform
	var bounds := AABB(frame * skeleton.get_bone_pose_position(_supports[0]), Vector3.ZERO)
	for i in _supports.size():
		var pose := frame * skeleton.get_bone_pose(_supports[i])
		for point: Vector3 in _resting[i]:
			bounds = bounds.expand(pose * point)
	return bounds


func arms(i: int, upper: Node3D, lower: Node3D, hand: Node3D) -> void:
	if _wave > .001:
		_blend(WAVE, _wave_at, 3 * i, _wave, upper, lower, hand)


func _blend(clip: Animation, time: float, first: int, weight: float,
		upper: Node3D, lower: Node3D, hand: Node3D) -> void:
	upper.quaternion = upper.quaternion.slerp(clip.rotation_track_interpolate(first,time),weight).normalized()
	lower.quaternion = lower.quaternion.slerp(clip.rotation_track_interpolate(first+1,time),weight).normalized()
	hand.quaternion = hand.quaternion.slerp(clip.rotation_track_interpolate(first+2,time),weight).normalized()


# Keep shoulder and elbow volume as the arm bends, rises to the side
# or reaches out. Local rotations make the same corrections work seated.
func _sleeve(i: int, weight: float) -> void:
	var shoulder := _joints[1 + 3 * i].quaternion
	var elbow := _joints[2 + 3 * i].quaternion
	var wrist := _joints[3 + 3 * i].quaternion
	var bend := smoothstep(.215, .74, Vector3(elbow.x, elbow.y, elbow.z).length())
	var spread := smoothstep(.406, .873, absf(shoulder.z))
	var twist := smoothstep(.09, .652, absf(wrist.y))
	var reach := smoothstep(.25, .78, absf(shoulder.x))
	var first := Paw.BOUND + 1 + RUN_SHAPES.size() + 3 * i
	suit.set_blend_shape_value(first, weight * bend)
	suit.set_blend_shape_value(first + 1, weight * maxf(spread * (1. - .67 * reach), twist))
	suit.set_blend_shape_value(first + 2, weight * reach)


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
		_sleeve(i, 1. - gallop.weight)
		var leg = actor._gait.feet[i]
		var active: float = (1. - actor._sit) * (1. - gallop.weight)
		var fold := smoothstep(.27, 2.14, leg.calf.rotation.x)
		var lift := smoothstep(.21, 1.475, -leg.thigh.rotation.x)
		suit.set_blend_shape_value(Paw.FOLD_L + 2 * i, active * fold)
		suit.set_blend_shape_value(Paw.STRIDE_L + 2 * i, active * lift)
	suit.set_blend_shape_value(Paw.SEAT, actor._sit)
	suit.set_blend_shape_value(Paw.BOUND, gallop.weight)
	face.set_blend_shape_value(FACE_BOUND, gallop.weight)
	# The corrective shapes follow the same timeline as the feet, including
	# when the cadence changes or a gesture interrupts a stride.
	for i in RUN_SHAPES.size():
		var amount := gallop.sample_shape(RUN_SHAPES[i]) if gallop.weight > .0 else .0
		suit.set_blend_shape_value(Paw.BOUND + 1 + i, gallop.weight * amount)
		face.set_blend_shape_value(FACE_BOUND + 1 + i, gallop.weight * amount)
	var close: float = .12 + .32 * actor._gait.run + .29 * actor._gait.move
	close *= (1. - gallop.weight) * (1. - actor._knockout)
	close *= 1. - maxf(actor._work, maxf(actor._joy, actor._wave))
	close = maxf(close, .6 * actor._carry * (1. - gallop.weight) + .31 * actor._pickup)
	suit.set_blend_shape_value(Paw.GRIP_L, clampf(close, 0., 1.))
	suit.set_blend_shape_value(Paw.GRIP_R, clampf(close + .41 * actor._phone, 0., 1.))
	suit.set_blend_shape_value(Paw.FAN_L, actor._joy)
	suit.set_blend_shape_value(Paw.FAN_R, maxf(actor._joy, (.78 + .19 * sin(_wave_at * TAU / WAVE.length * 4. - .71)) * _wave))


func expression(actor, blink: float, smile: float, x: float, y: float) -> void:
	var lift: float = .14 * smile + 25. * actor._daily.expression.z
	var laugh := clampf(.76 * smile + .22 * actor._joy,0.,1.)
	var raised := Vector2(lift + .59 * actor._thinking, lift)
	if _wave > .001:
		blink = maxf(blink, _wave * WAVE.blend_shape_track_interpolate(ClipTrack.BLINK,_wave_at))
		laugh = lerpf(laugh, WAVE.blend_shape_track_interpolate(ClipTrack.LAUGH,_wave_at), _wave)
		raised = raised.lerp(Vector2(WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_L,_wave_at),
			WAVE.blend_shape_track_interpolate(ClipTrack.LIFT_R,_wave_at)),_wave)
	var search := absf(_listen) + _sniff
	raised.x += .27 * maxf(-_ear, .0) + .155 * _sniff + .32 * actor._checking
	raised.y += .27 * maxf(_ear, .0) + .18 * _sniff
	x += .41 * _dart - .23 * _listen
	y += .082 * search
	var focus: float = .23 * actor._work + .13 * actor._carry + .11 * actor._phone
	var reading: float = actor._phone + actor._work
	x += reading * .192 * sin(actor._age * 2.86) + .16 * actor._checking
	if gallop.weight > .0:
		laugh = lerpf(laugh, gallop.sample_shape(&"Body/Head:Laugh"), gallop.weight)
		raised = raised.lerp(Vector2(gallop.sample_shape(&"Body/Head:LiftL"),
			gallop.sample_shape(&"Body/Head:LiftR")), gallop.weight)
		focus = lerpf(focus, gallop.sample_shape(&"Body/Head:Focus"), gallop.weight)
	# The upper lid follows the cornea on the way down. Lift the closed
	# crease on a laugh, let it settle into a shallow U during sleep.
	face.set_blend_shape_value(BLINK_ARC, 4. * blink * (1. - blink))
	face.set_blend_shape_value(CHEER, blink * smile)
	face.set_blend_shape_value(BLINK_L,blink)
	face.set_blend_shape_value(BLINK_R,blink)
	face.set_blend_shape_value(LIFT_L,clampf(raised.x,0.,1.))
	face.set_blend_shape_value(LIFT_R,clampf(raised.y,0.,1.))
	var openness := (1. - blink) * (1. - blink)
	var gaze := Vector2(x, y).limit_length(.6) * openness
	face.set_blend_shape_value(RIGHT, maxf(gaze.x, 0.))
	face.set_blend_shape_value(LEFT, maxf(-gaze.x, 0.))
	face.set_blend_shape_value(UP, maxf(gaze.y, 0.))
	face.set_blend_shape_value(DOWN, maxf(-gaze.y, 0.))
	face.set_blend_shape_value(LAUGH,laugh)
	face.set_blend_shape_value(OOH, .23 * actor._thinking)
	face.set_blend_shape_value(FOCUS, focus * openness)
	face.set_blend_shape_value(SNIFF, _sniff)
