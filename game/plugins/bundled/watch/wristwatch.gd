extends MeshInstance3D
## The watch shares one rigid surface. The strap and readings belong to each wearer.
const STRAPS := ["Lagoon", "Mandarin", "Blueberry", "Graphite"]
const COLORS := [Color("17b49f"), Color("ff7957"), Color("9580e7"), Color("435974")]
const MODEL := preload("res://plugins/bundled/watch/wristwatch.glb")
const FINISH := preload("res://plugins/bundled/watch/wristwatch.gdshader")
static var _shared: ArrayMesh


func _init() -> void:
	name = &"NookenWatch"
	position = Vector3(0., -.091, -.005)
	hide()
	if not _shared:
		var source := MODEL.instantiate()
		_shared = (source.get_node(^"Wristwatch") as MeshInstance3D).mesh
		source.free()
		var material := ShaderMaterial.new()
		material.shader = FINISH
		_shared.surface_set_material(0, material)
	mesh = _shared


func strap(index: int) -> void:
	set_instance_shader_parameter(&"strap", COLORS[clampi(index, 0, COLORS.size() - 1)])


func levels(values: Vector3) -> void:
	set_instance_shader_parameter(&"meters", values)
