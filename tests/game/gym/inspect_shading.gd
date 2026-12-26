extends RefCounted
## Per-inspector materials. Skinning and blend shapes stay on the live instance.
## Keep project vertex programs, including their motion includes and uniforms.

const SURFACE := preload("res://qa/gym/inspect_surface.gdshader")
const VIEWS := ["clay", "wire", "uv", "normals", "silhouette"]
const LINES := 5

var _materials: Dictionary = {}
var _programs: Dictionary = {}


func clear() -> void:
	_materials.clear()
	_programs.clear()


func _program(shader: Shader, wire: bool, cull: int) -> Shader:
	var prefix := ""
	var flags := ""
	if cull == BaseMaterial3D.CULL_DISABLED: flags = ", cull_disabled"
	if cull == BaseMaterial3D.CULL_FRONT: flags = ", cull_front"
	if shader:
		var text := shader.code
		var end := text.find("void fragment(")
		if end > 0 and text.contains("shader_type spatial;"):
			for option in ["cull_disabled", "cull_front", "world_vertex_coords", "skip_vertex_transform"]:
				if text.contains(option): flags += ", " + option
			# The Landside shaders declare their inputs and vertex stage before
			# fragment(). Keep the includes, replacing the original render modes.
			var header := text.left(end)
			if header.contains("void vertex(") or header.contains(".gdshaderinc"):
				var modes := RegEx.create_from_string("(?m)^\\s*render_mode[^;]*;")
				prefix = modes.sub(header.replace("shader_type spatial;", ""), "", true)
	var result := Shader.new()
	if wire: flags += ", wireframe"
	result.code = SURFACE.code.replace("fog_disabled;", "fog_disabled" + flags + ";") \
			.replace("// GYM_VERTEX", prefix)
	return result


func material(original: Material, view: String) -> ShaderMaterial:
	var source := original as ShaderMaterial
	var shader := source.shader if source else null
	var cull: int = original.cull_mode if original is BaseMaterial3D else BaseMaterial3D.CULL_BACK
	var id: Variant = source if source else cull
	var program: Variant = shader if shader else cull
	if not _materials.has(id) or _materials[id].shader != shader:
		if not _programs.has(program): _programs[program] = _program(shader, false, cull)
		var paint := ShaderMaterial.new()
		paint.shader = _programs[program]
		var names: Array[StringName] = []
		for uniform: Dictionary in paint.shader.get_shader_uniform_list():
			if not String(uniform.name).begins_with("gym_inspect_"):
				names.append(uniform.name)
		_materials[id] = { "shader": shader, "paint": paint, "edges": null,
				"uniforms": names, "last": {}, "view": "" }
	var entry: Dictionary = _materials[id]
	var result: ShaderMaterial = entry.paint
	if entry.view == view: return result
	entry.view = view
	entry.last.clear()
	result.set_shader_parameter(&"gym_inspect_mode", VIEWS.find(view))
	if view == "wire" and not entry.edges:
		var key := [program, "wire"]
		if not _programs.has(key): _programs[key] = _program(shader, true, cull)
		entry.edges = ShaderMaterial.new()
		entry.edges.shader = _programs[key]
		entry.edges.set_shader_parameter(&"gym_inspect_mode", LINES)
	result.next_pass = entry.edges if view == "wire" else null
	return result


func sync() -> void:
	for source in _materials:
		if not source is ShaderMaterial: continue
		var entry: Dictionary = _materials[source]
		for uniform: StringName in entry.uniforms:
			var value: Variant = source.get_shader_parameter(uniform)
			if entry.last.get(uniform) == value: continue
			entry.last[uniform] = value
			entry.paint.set_shader_parameter(uniform, value)
			if entry.view == "wire": entry.edges.set_shader_parameter(uniform, value)
