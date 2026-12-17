extends SceneTree
## godot --headless --path island --script res://qa/trees_test.gd

const Props := preload("res://world/props.gd")
# Full-detail triangle and vertex counts before the trunk and wind redesign.
const BUDGET := {"fir": Vector2i(10948, 5866), "pear_tree": Vector2i(20060, 10976), "cherry_tree": Vector2i(29918, 16943)}
var failures := 0


func _initialize() -> void:
	for kind: String in BUDGET:
		var tree := Props.make(kind) as MeshInstance3D
		check(tree.mesh.get_surface_count() == 1, kind + " must keep a single draw surface")
		check_tree(kind, tree.mesh.surface_get_arrays(0))
		tree.free()
	print("Tree failures = ", failures)
	quit(1 if failures else 0)


func check(ok: bool, message: String) -> void:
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
	check(indices.size() <= 3 * BUDGET[kind].x and points.size() <= BUDGET[kind].y, kind + " geometry budget")
	check(roots > 0 and moving_roots == 0, kind + " roots must stay planted")
	check(tip_flex > .75 and tip_flex <= 1.18, kind + " crown flex must fit the wind margin")
	if kind == "cherry_tree":
		check(petals.size() == 21, "Petal timings were overwritten by wind")
	print(kind, " triangles ", indices.size() / 3, " vertices ", points.size(), " crown flex ", tip_flex)
