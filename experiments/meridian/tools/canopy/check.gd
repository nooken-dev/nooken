extends SceneTree

const TREE := preload("res://canopy/tree.gd")
const CYPRESS := preload("res://canopy/cypress.gd")
const BRACKEN := preload("res://canopy/bracken.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var materials := {}
	var shapes := {}
	for form in 2:
		for fall in [false, true]:
			var tree := TREE.new()
			tree.variant = form
			tree.autumn = fall
			root.add_child(tree)
			var wood := tree.find_child("Wood", true, false) as MeshInstance3D
			var leaves := tree.find_child("Foliage", true, false) as MeshInstance3D
			var proxy := tree.find_child("Silhouette", true, false) as MeshInstance3D
			if not (wood and leaves and proxy):
				push_error("Expected wood, foliage and a shadow silhouette")
				quit(1)
				return
			var height := leaves.get_aabb().end.y
			var ok := height > 5.7 and height < 6.35 and wood.get_aabb().position.y < -0.45
			ok = ok and wood.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ok = ok and leaves.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ok = ok and proxy.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			if not ok or not leaves.material_override or not wood.material_override:
				push_error("Incorrect bounds, shadow configuration or missing pigment")
				quit(1)
				return
			materials[leaves.material_override] = true
			shapes[leaves.mesh] = true
	if materials.size() != 2 or shapes.size() != 2:
		push_error("Expected two shared silhouettes and two shared leaf palettes")
		quit(1)
		return
	var patch := Node3D.new()
	root.add_child(patch)
	var poses: Array[Transform3D] = []
	for i in 20:
		poses.append(Transform3D(Basis(Vector3.UP, i * 0.92), Vector3(i, 0, -2.0)))
	for plant in [CYPRESS, BRACKEN]:
		var batch: MultiMeshInstance3D = plant.plant(patch, poses)
		var solo: MeshInstance3D = plant.new()
		patch.add_child(solo)
		var shared := batch.material_override == solo.material_override
		if not shared or not solo.mesh or solo.mesh.get_surface_count() != 1:
			push_error("Each small plant should share a single draw surface")
			quit(1)
			return
		if batch.multimesh.instance_count != poses.size() or batch.multimesh.mesh != solo.mesh:
			push_error("Invalid wayside plant batch")
			quit(1)
			return
	print("Canopy passed four tree palettes and silhouettes plus two 20-plant batches")
	quit()
