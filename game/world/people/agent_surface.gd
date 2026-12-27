extends RefCounted
## The textured surface follows the existing crew joints and equipment sockets.

const FABRIC := preload("res://world/people/agent_surface.gdshader")
const RabbitArmClearance := preload("res://world/people/rabbit_arm_clearance.gd")
const RETAINED := [&"Notebook", &"Pencil", &"Phone"]
const ARM_DRIVERS := {"Arm": "Body", "Forearm": "Arm", "Hand": "Forearm"}
const ARM_BLENDS := {
	"ShoulderBlend": ["Body", "Arm"],
	"ElbowBlend": ["Arm", "Forearm"],
	"WristBlend": ["Forearm", "Hand"],
}
const SCENES := {
	"axolotl": "res://world/people/agents/axolotl.glb",
	"fox": "res://world/people/agents/fox.glb",
	"otter": "res://world/people/agents/otter.glb",
	"owl": "res://world/people/agents/owl.glb",
	"puffin": "res://world/people/agents/puffin.glb",
	"rabbit": "res://world/people/agents/rabbit.glb",
	"red_panda": "res://world/people/agents/red_panda.glb",
}

static var _materials: Dictionary[Texture2D, ShaderMaterial] = {}
static var _floor_samples: Dictionary[Mesh, Array] = {}

var _skeleton: Skeleton3D
var _mesh: MeshInstance3D
var _joints: Array[Node3D] = []
var _inverse: Array[Transform3D] = []
var _arm_parent := PackedInt32Array()
var _arm_offset := PackedVector3Array()
var _correction := PackedVector3Array()
var _skin_delta: Array[Transform3D] = []
var _arm_blends: Dictionary[int, Vector2i] = {}
var _hands := Vector2i(-1, -1)
var _face := Vector4.INF
var _rabbit_head := -1
var _rabbit_body := -1


static func scene(kind: String) -> PackedScene:
	var path: String = SCENES.get(kind, "")
	return load(path) if path else null


func mount(parent: Node3D, source: PackedScene, parts: Dictionary, kind := "") -> void:
	var visual := source.instantiate() as Node3D
	parent.add_child(visual)
	_skeleton = visual.find_children("*", "Skeleton3D", true, false)[0]
	_mesh = visual.find_children("*", "MeshInstance3D", true, false)[0]
	if kind == "rabbit":
		_rabbit_head = _skeleton.find_bone(&"Head")
		_rabbit_body = _skeleton.find_bone(&"Body")
	_mesh.lod_bias = 2.
	_mesh.custom_aabb = AABB(Vector3(-.96, -.54, -.86), Vector3(1.92, 2.84, 1.92))
	for surface in _mesh.mesh.get_surface_count():
		var material := _mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		var texture := material.albedo_texture
		if not _materials.has(texture):
			var paint := ShaderMaterial.new()
			paint.shader = FABRIC
			paint.set_shader_parameter(&"artwork", texture)
			_materials[texture] = paint
		_mesh.set_surface_override_material(surface, _materials[texture])
	var local := _skeleton.global_transform.affine_inverse()
	_arm_parent.resize(_skeleton.get_bone_count())
	_arm_parent.fill(-1)
	_arm_offset.resize(_skeleton.get_bone_count())
	_correction.resize(_skeleton.get_bone_count())
	_skin_delta.resize(_skeleton.get_bone_count())
	for i in _skeleton.get_bone_count():
		var id := _skeleton.get_bone_name(i)
		var fallback: Node3D = parts.Body if id == &"Tail" else parts.Head
		var joint: Node3D = parts.get(id, fallback)
		_joints.append(joint)
		var bind := local * joint.global_transform
		_inverse.append(bind.affine_inverse())
		var name := String(id)
		var side := name.right(1)
		var part_name := name.left(-1)
		var pair: Array = ARM_BLENDS.get(part_name, [])
		if not pair.is_empty():
			var first := String(pair[0])
			_arm_blends[i] = Vector2i(_skeleton.find_bone(first if first == "Body" else first + side),
				_skeleton.find_bone(pair[1] + side))
		var pivot := _skeleton.get_bone_rest(i).origin
		var upper: String = ARM_DRIVERS.get(part_name, "")
		if pivot != Vector3.ZERO and not upper.is_empty():
			_arm_parent[i] = _skeleton.find_bone(upper if upper == "Body" else upper + side)
			_arm_offset[i] = pivot - bind.origin
			if part_name == "Hand": _hands[int(side == "R")] = i
	for part: Node3D in parts.values():
		if part is MeshInstance3D and not part.name in RETAINED:
			part.layers = 0
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func dress(color: Color) -> void:
	_mesh.set_instance_shader_parameter(&"coat_enabled", color.a)
	_mesh.set_instance_shader_parameter(&"coat_color", color)


func pose(lids: Vector3, smile: float, jaw: float, contact := Vector2.ZERO) -> void:
	var local := _skeleton.global_transform.affine_inverse()
	for i in _joints.size():
		if _arm_blends.has(i): continue
		var delta := local * _joints[i].global_transform * _inverse[i]
		var pivot := _skeleton.get_bone_rest(i).origin
		var parent := _arm_parent[i]
		if parent >= 0:
			var upper := local * _joints[parent].global_transform * _inverse[parent]
			var offset := _arm_offset[i]
			# Carry each fitted hinge with the preceding segment. Preserve
			# the contact rig's rotations and any deliberate reach extension.
			_correction[i] = _correction[parent] + upper.basis * offset - delta.basis * offset
		delta.origin += _correction[i]
		_skin_delta[i] = delta
	for side in 2:
		if _hands[side] >= 0 and contact[side] > .001:
			_place_grip(_hands[side], local, contact[side])
		if _rabbit_head >= 0:
			_clear_rabbit_arm(_hands[side], -1. if side == 0 else 1.)
	for i in _joints.size():
		if _arm_blends.has(i): continue
		var delta := _skin_delta[i]
		_skeleton.set_bone_pose_position(i, delta * _skeleton.get_bone_rest(i).origin)
		_skeleton.set_bone_pose_rotation(i, delta.basis.get_rotation_quaternion())
		_skeleton.set_bone_pose_scale(i, delta.basis.get_scale())
	for i in _arm_blends:
		var joint := _arm_blends[i]
		var a := _skin_delta[joint.x]
		var b := _skin_delta[joint.y]
		var pivot := _skeleton.get_bone_rest(i).origin
		_skeleton.set_bone_pose_position(i, (a * pivot).lerp(b * pivot, .5))
		_skeleton.set_bone_pose_rotation(i, a.basis.get_rotation_quaternion().slerp(
			b.basis.get_rotation_quaternion(), .5))
		_skeleton.set_bone_pose_scale(i, a.basis.get_scale().lerp(b.basis.get_scale(), .5))
	expression(lids, smile, jaw)


func _clear_rabbit_arm(hand: int, side: float) -> void:
	var forearm := _arm_parent[hand]
	var upper := _arm_parent[forearm]
	var shoulder := _skin_delta[upper] * _skeleton.get_bone_rest(upper).origin
	var elbow := _skeleton.get_bone_rest(forearm).origin
	var wrist := _skeleton.get_bone_rest(hand).origin
	var finger_axis := elbow.direction_to(wrist)
	var palm := wrist + finger_axis * .055
	var fingertips := wrist + finger_axis * .108
	var bend := _skin_delta[forearm] * elbow
	var turns := RabbitArmClearance.turns(shoulder, bend, _skin_delta[hand] * wrist,
		_skin_delta[hand] * palm, _skin_delta[hand] * fingertips,
		_skin_delta[_rabbit_head], _skin_delta[_rabbit_body], side)
	if turns.is_empty():
		return
	var sleeve := Basis(turns[0])
	var cuff := Basis(turns[1])
	var arm := Transform3D(sleeve, shoulder - sleeve * shoulder)
	var lower := Transform3D(cuff, arm * bend - cuff * bend)
	_skin_delta[upper] = arm * _skin_delta[upper]
	_skin_delta[forearm] = lower * _skin_delta[forearm]
	_skin_delta[hand] = lower * _skin_delta[hand]


func _place_grip(hand: int, local: Transform3D, weight: float) -> void:
	var forearm := _arm_parent[hand]
	var upper := _arm_parent[forearm]
	var shoulder := _skeleton.get_bone_rest(upper).origin
	var elbow := _skeleton.get_bone_rest(forearm).origin
	var wrist := _skeleton.get_bone_rest(hand).origin
	var upper_span := elbow - shoulder
	var lower_span := wrist - elbow
	var paw := lower_span.normalized() * .042
	var start := _skin_delta[upper] * shoulder
	var bend := _skin_delta[forearm] * elbow
	var end := _skin_delta[hand] * wrist
	var original := local * _joints[hand].global_transform
	var grip := original * Vector3(.0, -.042, .006)
	var hand_basis := _skin_delta[hand].basis.orthonormalized()
	var grip_basis := original.basis.orthonormalized() * Basis(Quaternion(paw.normalized(), Vector3.DOWN))
	var direction := grip - grip_basis * paw - start
	if direction.length_squared() < .000001: return
	var axis := direction.normalized()
	var a := upper_span.length()
	var b := lower_span.length()
	var reach := clampf(direction.length(), absf(a - b) + .003, (a + b) * 1.28)
	var stretch := maxf(1., reach / (a + b - .002))
	a *= stretch
	b *= stretch
	var along := (a * a - b * b + reach * reach) / (2. * reach)
	var pole := (bend - start).slide(axis)
	if pole.length_squared() < .000001:
		pole = (Vector3.BACK if absf(axis.z) < .9 else Vector3.RIGHT).slide(axis)
	var height := sqrt(maxf(.0, a * a - along * along))
	var next_bend := bend.lerp(start + axis * along + pole.normalized() * height, weight)
	var next_end := end.lerp(start + axis * reach, weight)
	_align_segment(upper, shoulder, start, upper_span, next_bend - start)
	_align_segment(forearm, elbow, next_bend, lower_span, next_end - next_bend)
	var basis := hand_basis.slerp(grip_basis, weight)
	_skin_delta[hand] = Transform3D(basis, next_end - basis * wrist)


func _align_segment(id: int, rest: Vector3, posed: Vector3, span: Vector3, aim: Vector3) -> void:
	var basis := _skin_delta[id].basis.orthonormalized()
	basis = Basis(Quaternion((basis * span).normalized(), aim.normalized())) * basis
	_skin_delta[id] = Transform3D(basis, posed - basis * rest)


func palm(side: int) -> Vector3:
	var hand := _hands[side]
	if hand < 0: return Vector3.INF
	var lower := _skeleton.get_bone_rest(_arm_parent[hand]).origin
	var wrist := _skeleton.get_bone_rest(hand).origin
	return _skeleton.to_global(_skeleton.get_bone_global_pose(hand) * (lower.direction_to(wrist) * .042))


func fall_bounds(frame: Transform3D) -> AABB:
	var mesh := _mesh.mesh
	if not _floor_samples.has(mesh):
		var vertices := PackedVector3Array()
		var indices := PackedInt32Array()
		var skin_weights := PackedFloat32Array()
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
			indices.append_array(arrays[Mesh.ARRAY_BONES])
			skin_weights.append_array(arrays[Mesh.ARRAY_WEIGHTS])
		_floor_samples[mesh] = [vertices, indices, skin_weights, _depth_samples(vertices)]
	var samples: Array = _floor_samples[mesh]
	var points: PackedVector3Array = samples[0]
	var bones: PackedInt32Array = samples[1]
	var weights: PackedFloat32Array = samples[2]
	var silhouette: PackedInt32Array = samples[3]
	var world := frame * _mesh.global_transform
	var joints: Array[Transform3D] = []
	for i in _mesh.skin.get_bind_count():
		var name := _mesh.skin.get_bind_name(i)
		var id := _skeleton.find_bone(name) if name else _mesh.skin.get_bind_bone(i)
		joints.append(world * _skeleton.get_bone_global_pose(id) * _mesh.skin.get_bind_pose(i))
	var bounds := AABB()
	var first := true
	for i in silhouette:
		var point := Vector3.ZERO
		for j in 4:
			var slot := i * 4 + j
			if weights[slot] > .0:
				point += (joints[bones[slot]] * points[i]) * weights[slot]
		bounds = AABB(point, Vector3.ZERO) if first else bounds.expand(point)
		first = false
	return bounds


static func _depth_samples(points: PackedVector3Array) -> PackedInt32Array:
	# Preserve the front and back silhouette at each height across the scan.
	# The back supports the actor when the fall rotates it onto the ground.
	var cells: Dictionary[Vector2i, Vector2i] = {}
	for i in points.size():
		var point := points[i]
		var cell := Vector2i(floori(point.x * 14.), floori(point.y * 14.))
		var limits: Vector2i = cells.get(cell, Vector2i(i, i))
		if point.z < points[limits.x].z: limits.x = i
		if point.z > points[limits.y].z: limits.y = i
		cells[cell] = limits
	var samples := PackedInt32Array()
	for limits in cells.values():
		samples.append(limits.x)
		if limits.x != limits.y: samples.append(limits.y)
	return samples


func expression(lids: Vector3, smile: float, jaw: float) -> void:
	var face := Vector4(lids.x, lids.y, clampf(smile, 0., 1.), clampf(jaw, 0., 1.))
	if _face == face:
		return
	_face = face
	_mesh.set_instance_shader_parameter(&"lids", Vector2(face.x, face.y))
	_mesh.set_blend_shape_value(0, face.x)
	_mesh.set_blend_shape_value(1, face.y)
	_mesh.set_blend_shape_value(2, face.z)
	_mesh.set_blend_shape_value(3, face.w)
