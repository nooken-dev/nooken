extends MeshInstance3D

## Both species share one texture, one shader and two cached mesh resources.
## The optional batch takes transforms in the supplied parent's local space.
const SOURCE := preload("res://canopy/sprigs.glb")
static var _stored: Dictionary[StringName, Mesh] = {}
static var _pigment: ShaderMaterial


static func _shape(species: StringName) -> Mesh:
	if _stored.is_empty():
		_pigment = ShaderMaterial.new()
		_pigment.shader = preload("res://canopy/sprigs.gdshader")
		_pigment.set_shader_parameter("stamp", preload("res://canopy/sprigs.png"))
		var source := SOURCE.instantiate()
		for part: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
			_stored[part.name] = part.mesh
		source.free()
	return _stored[species]


func _start(species: StringName) -> void:
	mesh = _shape(species)
	material_override = _pigment
	extra_cull_margin = 0.09


static func _plant(parent: Node3D, poses: Array[Transform3D], species: StringName) -> MultiMeshInstance3D:
	var group := MultiMeshInstance3D.new()
	group.name = species
	var plants := MultiMesh.new()
	plants.transform_format = MultiMesh.TRANSFORM_3D
	plants.mesh = _shape(species)
	plants.instance_count = poses.size()
	for i in poses.size():
		plants.set_instance_transform(i, poses[i])
	group.multimesh = plants
	group.extra_cull_margin = 0.09
	group.material_override = _pigment
	parent.add_child(group)
	return group
