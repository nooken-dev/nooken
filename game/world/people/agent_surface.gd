extends RefCounted
## The textured surface follows the existing crew joints and equipment sockets.

const FABRIC := preload("res://world/people/agent_surface.gdshader")
const RETAINED := [&"Notebook", &"Pencil", &"Phone"]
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

var _skeleton: Skeleton3D
var _mesh: MeshInstance3D
var _joints: Array[Node3D] = []
var _inverse: Array[Transform3D] = []
var _face := Vector4.INF


static func scene(kind: String) -> PackedScene:
	var path: String = SCENES.get(kind, "")
	return load(path) if path else null


func mount(parent: Node3D, source: PackedScene, parts: Dictionary) -> void:
	var visual := source.instantiate() as Node3D
	parent.add_child(visual)
	_skeleton = visual.find_children("*", "Skeleton3D", true, false)[0]
	_mesh = visual.find_children("*", "MeshInstance3D", true, false)[0]
	_mesh.lod_bias = 2.
	_mesh.custom_aabb = AABB(Vector3(-.96, -.54, -.86), Vector3(1.92, 2.84, 1.92))
	var material := _mesh.mesh.surface_get_material(0) as StandardMaterial3D
	var texture := material.albedo_texture
	if not _materials.has(texture):
		var paint := ShaderMaterial.new()
		paint.shader = FABRIC
		paint.set_shader_parameter(&"artwork", texture)
		_materials[texture] = paint
	_mesh.material_override = _materials[texture]
	var local := _skeleton.global_transform.affine_inverse()
	for i in _skeleton.get_bone_count():
		var id := _skeleton.get_bone_name(i)
		var fallback: Node3D = parts.Body if id == &"Tail" else parts.Head
		var joint: Node3D = parts.get(id, fallback)
		_joints.append(joint)
		_inverse.append((local * joint.global_transform).affine_inverse())
	for part: Node3D in parts.values():
		if part is MeshInstance3D and not part.name in RETAINED:
			part.layers = 0
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func dress(color: Color) -> void:
	_mesh.set_instance_shader_parameter(&"coat_enabled", color.a)
	_mesh.set_instance_shader_parameter(&"coat_color", color)


func pose(lids: Vector3, smile: float, jaw: float) -> void:
	var local := _skeleton.global_transform.affine_inverse()
	for i in _joints.size():
		var delta := local * _joints[i].global_transform * _inverse[i]
		_skeleton.set_bone_pose_position(i, delta.origin)
		_skeleton.set_bone_pose_rotation(i, delta.basis.get_rotation_quaternion())
		_skeleton.set_bone_pose_scale(i, delta.basis.get_scale())
	expression(lids, smile, jaw)


func expression(lids: Vector3, smile: float, jaw: float) -> void:
	var face := Vector4(lids.x, lids.y, clampf(smile, 0., 1.), clampf(jaw, 0., 1.))
	if _face == face:
		return
	_face = face
	_mesh.set_blend_shape_value(0, face.x)
	_mesh.set_blend_shape_value(1, face.y)
	_mesh.set_blend_shape_value(2, face.z)
	_mesh.set_blend_shape_value(3, face.w)
