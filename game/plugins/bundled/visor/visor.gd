extends MeshInstance3D
## The single imported surface follows the Head pivot and participates in wall clearance.
const MODEL := preload("res://plugins/bundled/visor/visor.glb")
const FINISH := preload("res://plugins/bundled/visor/visor.gdshader")
static var _shared: ArrayMesh


func _init() -> void:
	name = &"Visor"
	hide()
	if not _shared:
		var source := MODEL.instantiate()
		_shared = (source.get_node(^"Visor") as MeshInstance3D).mesh
		source.free()
		var material := ShaderMaterial.new()
		material.shader = FINISH
		_shared.surface_set_material(0, material)
	mesh = _shared
