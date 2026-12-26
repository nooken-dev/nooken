extends RefCounted
## Live model inspection. Call update after the actor has chosen its pose and props.
## Only the bound render instances change. Scripts still see their own materials,
## layer masks and visibility, including any updates made while inspecting.

const Shading := preload("res://qa/gym/inspect_shading.gd")

var _root: Node3D
var _part := ""
var _view := "lit"
var _shading := Shading.new()
var _counts: Dictionary[Mesh, Dictionary] = {}
var _parts: Array[String] = []
var _summary: Dictionary
# A prop can be freed between two updates. Untyped keys permit erasing its
# stale handle without trying to cast a deleted node back to GeometryInstance3D.
var _masked := {}
var _styled := {}


func _init() -> void:
	_empty()


func bind(root: Node3D) -> void:
	clear()
	_root = root
	update()


func summary() -> Dictionary:
	return _summary.duplicate()


func parts() -> Array[String]:
	return _parts.duplicate()


func isolate(part: String) -> void:
	_part = part if part in _parts else ""
	update()


func mode(view: String) -> void:
	if view == _view: return
	_view = view if view in Shading.VIEWS else "lit"
	update()


func _empty() -> void:
	_parts.clear()
	_summary = { "triangles": 0, "vertices": 0, "meshes": 0, "surfaces": 0,
			"uv": 0, "bounds": AABB() }


func clear() -> void:
	for node in _masked:
		if is_instance_valid(node): RenderingServer.instance_set_layer_mask(node.get_instance(), node.layers)
	for node in _styled:
		if is_instance_valid(node): _restore(node)
	_masked.clear()
	_styled.clear()
	_counts.clear()
	_shading.clear()
	_empty()
	_root = null
	_part = ""
	_view = "lit"


func _restore(node: GeometryInstance3D) -> void:
	var instance := node.get_instance()
	var base := node.material_override
	var overlay := node.material_overlay
	RenderingServer.instance_geometry_set_material_override(instance, base.get_rid() if base else RID())
	RenderingServer.instance_geometry_set_material_overlay(instance, overlay.get_rid() if overlay else RID())


func _geometry(node: GeometryInstance3D) -> Mesh:
	if node is MeshInstance3D: return node.mesh
	if node is MultiMeshInstance3D and node.multimesh: return node.multimesh.mesh
	return null


func _copies(node: GeometryInstance3D) -> int:
	if node is MultiMeshInstance3D:
		var group: MultiMesh = node.multimesh
		return group.instance_count if group.visible_instance_count < 0 else group.visible_instance_count
	return 1


func _drawable(node: GeometryInstance3D) -> bool:
	# The courier's joint proxies and replaced character parts have no render layers.
	return node.layers != 0 and node.is_visible_in_tree() and node.transparency < 1.0 \
		and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
		and not node.is_queued_for_deletion()


func _contact(node: GeometryInstance3D, mesh: Mesh) -> bool:
	return (mesh is PlaneMesh or mesh is QuadMesh) \
		and node.name in [&"Contact", &"ContactShade", &"Shade", &"Shadow"]


func _paint(node: GeometryInstance3D, mesh: Mesh) -> void:
	if _view == "lit":
		if _styled.erase(node): _restore(node)
		return
	var original := node.material_override
	if not original and node is MeshInstance3D:
		original = node.get_active_material(0)
	if not original: original = mesh.surface_get_material(0)
	var inspection := _shading.material(original, _view)
	if _styled.has(node):
		var previous: Dictionary = _styled[node]
		if previous.paint == inspection and previous.base == node.material_override \
				and previous.overlay == node.material_overlay: return
	_styled[node] = { "paint": inspection, "base": node.material_override, "overlay": node.material_overlay }
	RenderingServer.instance_geometry_set_material_override(node.get_instance(), inspection.get_rid())
	RenderingServer.instance_geometry_set_material_overlay(node.get_instance(), RID())


func update() -> void:
	if not is_instance_valid(_root):
		clear()
		return
	_empty()
	# Revisit the hierarchy because tools and effects appear during a performance.
	var nodes := _root.find_children("*", "GeometryInstance3D", true, false)
	if _root is GeometryInstance3D: nodes.push_front(_root)
	var names: Dictionary[StringName, int] = {}
	for node in nodes:
		names[node.name] = names.get(node.name, 0) + 1
	var active: Dictionary[GeometryInstance3D, String] = {}
	for node: GeometryInstance3D in nodes:
		if not _drawable(node): continue
		var mesh := _geometry(node)
		if not mesh or mesh.get_surface_count() == 0 or _copies(node) == 0: continue
		if _contact(node, mesh):
			if _view != "lit" or not _part.is_empty(): active[node] = ""
			continue
		var label := String(node.name)
		if names[node.name] > 1: label = String(_root.get_path_to(node))
		_parts.append(label)
		active[node] = label
	if _part not in _parts: _part = ""
	for node in active:
		if active[node].is_empty() or not _part.is_empty() and active[node] != _part:
			# Mask just the drawable. Hiding a parent would hide its selected child too.
			RenderingServer.instance_set_layer_mask(node.get_instance(), 0)
			_masked[node] = true
			continue
		if _masked.erase(node): RenderingServer.instance_set_layer_mask(node.get_instance(), node.layers)
		var mesh := _geometry(node)
		var copies := _copies(node)
		_paint(node, mesh)
		if not _counts.has(mesh): _counts[mesh] = _measure(mesh)
		var count := _counts[mesh]
		var bounds := node.global_transform * node.get_aabb()
		_summary.bounds = bounds if not _summary.meshes else _summary.bounds.merge(bounds)
		_summary.meshes += 1
		_summary.surfaces += count.surfaces
		_summary.uv += count.uv
		_summary.vertices += count.vertices * copies
		_summary.triangles += count.triangles * copies
	for node in _masked.keys():
		if not is_instance_valid(node) or not active.has(node) or _view == "lit" and _part.is_empty():
			if is_instance_valid(node): RenderingServer.instance_set_layer_mask(node.get_instance(), node.layers)
			_masked.erase(node)
	for node in _styled.keys():
		if not is_instance_valid(node) or not active.has(node) or _view == "lit":
			if is_instance_valid(node): _restore(node)
			_styled.erase(node)
	if _view != "lit": _shading.sync()


# Many meshes pack material selectors into the UVs. A checker needs at least
# one triangle with a two-dimensional mapping on the first UV channel.
func _mapped(uv: PackedVector2Array, indices: PackedInt32Array, size: int, strip: bool) -> bool:
	if uv.is_empty(): return false
	for i in range(0, size - 2, 1 if strip else 3):
		var a := uv[i if indices.is_empty() else indices[i]]
		var b := uv[i + 1 if indices.is_empty() else indices[i + 1]]
		var c := uv[i + 2 if indices.is_empty() else indices[i + 2]]
		if absf((b - a).cross(c - a)) > 1.0e-12: return true
	return false


func _measure(mesh: Mesh) -> Dictionary:
	var count := { "vertices": 0, "triangles": 0, "surfaces": mesh.get_surface_count(), "uv": 0 }
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null: continue
		var vertices: int = arrays[Mesh.ARRAY_VERTEX].size()
		count.vertices += vertices
		var kind := Mesh.PRIMITIVE_TRIANGLES
		if mesh is ArrayMesh: kind = mesh.surface_get_primitive_type(surface)
		if kind != Mesh.PRIMITIVE_TRIANGLES and kind != Mesh.PRIMITIVE_TRIANGLE_STRIP: continue
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var size := vertices if indices.is_empty() else indices.size()
		var strip := kind == Mesh.PRIMITIVE_TRIANGLE_STRIP
		count.triangles += maxi(0, size - 2) if strip else floori(size / 3.0)
		if arrays[Mesh.ARRAY_TEX_UV] != null and _mapped(arrays[Mesh.ARRAY_TEX_UV], indices, size, strip):
			count.uv += 1
	return count
