extends RefCounted
## Each Blender object has its own animation pivot. Its scene position is
## only for display in the workshop. Keep the imported meshes and their LODs.

static func collect(scene: PackedScene) -> Dictionary[StringName, Mesh]:
	var source := scene.instantiate()
	var parts: Dictionary[StringName, Mesh] = {}
	for part in source.get_children():
		if part is MeshInstance3D:
			parts[part.name] = part.mesh
	source.free()
	return parts
