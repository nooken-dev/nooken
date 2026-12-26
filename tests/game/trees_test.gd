extends SceneTree
## godot --headless --path game --script res://qa/trees_test.gd

const Props := preload("res://world/props.gd")
const CLOSE_BUDGET := Vector2i(50000, 26000)
# Full-detail triangle and vertex counts before the trunk and wind redesign.
const BUDGET := {"fir": Vector2i(10948, 5866), "pear_tree": Vector2i(20060, 10976), "cherry_tree": Vector2i(29918, 16943)}
var failures := 0
var checks := 0


func _initialize() -> void:
	for kind: String in BUDGET:
		var tree := Props.make(kind) as MeshInstance3D
		check(tree.mesh.get_surface_count() == 1, kind + " must keep a single draw surface")
		check_tree(kind, tree.mesh.surface_get_arrays(0))
		tree.free()
	var near_mesh := Props.Pieces.mesh_for("pear_tree_near")
	check(near_mesh.get_surface_count() == 1, "Close orchard mesh must stay on one surface")
	check_tree("pear_tree_near", near_mesh.surface_get_arrays(0))
	var regular := Props.Pieces.mesh_for("pear_tree").get_aabb()
	check(regular.position.distance_to(near_mesh.get_aabb().position) < .04 and
		regular.end.distance_to(near_mesh.get_aabb().end) < .04, "Orchard detail levels agree on silhouette and placement")
	print("QA checks ", checks, " issues ", failures)
	quit(1 if failures else 0)


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func check_tree(kind: String, data: Array) -> void:
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var masks: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var roots := 0
	var moving_roots := 0
	var tip_flex := 0.
	var petals := {}
	for i in points.size():
		var tag := roundi(masks[i].x * 32.)
		if tag == 29 and points[i].y < .3:
			roots += 1
			if not is_zero_approx(masks[i].y):
				moving_roots += 1
		if points[i].y > 3.:
			tip_flex = maxf(tip_flex, masks[i].y)
		if tag == 26:
			petals[masks[i].y] = true
	var limit: Vector2i = BUDGET.get(kind, CLOSE_BUDGET)
	check(indices.size() <= 3 * limit.x and points.size() <= limit.y, kind + " geometry budget")
	check(roots > 0 and moving_roots == 0, kind + " roots must stay planted")
	check(tip_flex > .75 and tip_flex <= 1.18, kind + " crown flex must fit the wind margin")
	if kind == "cherry_tree":
		check(petals.size() == 21, "Petal timings were overwritten by wind")
	print(kind, " triangles ", indices.size() / 3, " vertices ", points.size(), " crown flex ", tip_flex)
