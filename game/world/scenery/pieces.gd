extends RefCounted
## Shared mesh/material catalogue for all built and planted objects in Nooken.
## Local +Z is the front of each building. All origins are at their ground centre.

const STROKES := preload("res://world/scenery/strokes.res")
const FORM := preload("res://world/scenery/form.gdshader")
const Paint := preload("res://assets/shaders/paint_material.gd")
const STATIC_FORM := preload("res://world/scenery/form_static.gdshader")
const SMOKE := preload("res://world/scenery/chimney.gdshader")
const CONTACT := preload("res://world/scenery/contact.gdshader")
const CONTACT_SIZE := {
	"pear_tree": Vector2(.781,.718), "fir": Vector2(.897,.871),
	"rock": Vector2(.793,.67), "flowers": Vector2(.457,.369),
	"bush": Vector2(.661,.502), "lamp": Vector2(.431,.431),
	"mailbox": Vector2(.331,.342)
}
const PALETTES := [
	# Glazed tile, limewash, painted wood, blossoms, fruit, foliage multiplier.
	["248E8C","FFE9BD","409285","FFFFFF","FFFFFF",Vector3(1.,1.,1.)],
	["D66738","FFEBCA","488C82","FF8264","FF915E",Vector3(.87,.97,1.22)],
	["476EAD","FFF4DC","B7613F","FFBC45","EAFF89",Vector3(1.16,1.02,.84)],
	["619249","FFE9C4","8B5D43","F3AAE4","FAC74F",Vector3(.83,.96,.91)],
	["815D8C","F9DFCE","436F90","BAA9FE","FF8D9B",Vector3(1.04,.94,1.16)],
	["E29B36","FFEDDB","508881","FFF8BD","FFFFFF",Vector3(1.21,1.02,.78)]
]
static var meshes := {}
static var paints := {}
static var _static_meshes: Dictionary[Mesh, bool] = {}
static var lamps: Array[WeakRef] = []
static var _lamp_limit := 32
static var evening := 0.0
static var precipitation := Vector2.ZERO
static var region_id := 0
static var contact_plane: PlaneMesh
static var smoke_mesh: MultiMesh
static var smoke_mat: ShaderMaterial


static func mesh_for(kind: String) -> Mesh:
	if not meshes.has(kind):
		var scene := load("res://world/scenery/%s.glb" % kind) as PackedScene
		if scene == null:
			return null
		var root := scene.instantiate()
		var part := root as MeshInstance3D
		if part == null:
			part = root.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
		meshes[kind] = part.mesh
		root.free()
	return meshes[kind]


static func material_for(style: int, mesh: Mesh = null) -> ShaderMaterial:
	style = posmod(style, PALETTES.size())
	var shader := STATIC_FORM if _static_vertices(mesh) else FORM
	var key := style + PALETTES.size() if shader == STATIC_FORM else style
	if not paints.has(key):
		var paint := Paint.new(shader)
		paint.set_shader_parameter("strokes",STROKES)
		var row: Array = PALETTES[style]
		var fields := ["tiles","plaster","joinery","petals","fruit"]
		for index in fields.size():
			paint.set_shader_parameter(fields[index], Color(row[index]))
		paint.set_shader_parameter("leaf_gain", row[5])
		paint.set_shader_parameter("evening", evening)
		paint.set_shader_parameter("precipitation", precipitation)
		paint.set_shader_parameter("region_id", region_id)
		paints[key] = paint
	return paints[key]


# Godot can use the imported shadow mesh when the paint never writes VERTEX.
# Check the baked door and wind tags once per imported mesh.
static func _static_vertices(mesh: Mesh) -> bool:
	if mesh == null: return false
	if _static_meshes.has(mesh): return _static_meshes[mesh]
	for surface in mesh.get_surface_count():
		var coordinates: Variant = mesh.surface_get_arrays(surface)[Mesh.ARRAY_TEX_UV]
		if coordinates == null: continue
		for uv: Vector2 in coordinates:
			if uv.y < -.5 or uv.y > .001:
				_static_meshes[mesh] = false
				return false
	_static_meshes[mesh] = true
	return true


static func set_time(value: float) -> void:
	evening = clampf(value, 0., 1.)
	if smoke_mat:
		smoke_mat.set_shader_parameter("evening",evening)
	for mat: ShaderMaterial in paints.values():
		mat.set_shader_parameter("evening", evening)
	_refresh_lamps()


static func set_region(value: int) -> void:
	region_id = value
	for mat: ShaderMaterial in paints.values():
		mat.set_shader_parameter("region_id", value)


static func set_weather(amount: Vector2) -> void:
	precipitation = amount
	for mat: ShaderMaterial in paints.values():
		mat.set_shader_parameter("precipitation", amount)


static func _refresh_lamps() -> void:
	for index in range(lamps.size()-1,-1,-1):
		var light := lamps[index].get_ref() as OmniLight3D
		if light:
			light.visible = evening > .05
			light.light_energy = float(light.get_meta("strength")) * evening
		else:
			lamps.remove_at(index)
	_lamp_limit = lamps.size()+32


static func make(kind: String, style: int = 0) -> Node3D:
	var shape := MeshInstance3D.new()
	shape.name = kind.to_pascal_case()
	shape.mesh = mesh_for(kind)
	if kind == "flowers": shape.lod_bias = 3.
	shape.material_override = material_for(style, shape.mesh)
	if kind in ["pear_tree","bush","fir"]:
		shape.set_instance_shader_parameter("canopy",2. if kind == "fir" else 1.)
	shape.extra_cull_margin = .07
	if CONTACT_SIZE.has(kind):
		if contact_plane == null:
			contact_plane = PlaneMesh.new()
			var contact := ShaderMaterial.new()
			contact.shader = CONTACT
			contact_plane.material = contact
		var shade := MeshInstance3D.new()
		shade.name = "Contact"
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shade.mesh = contact_plane
		var footprint: Vector2 = CONTACT_SIZE[kind]
		shade.scale = Vector3(footprint.x,1.,footprint.y)
		shade.position.y = .006
		shape.add_child(shade)
	if kind == "house":
		add_chimney(shape)
	var entry := kind == "house" or kind == "shop"
	if entry:
		shape.set_meta("bay_entry",true)
		add_lamp(shape, Vector3(0.,1.981,2.571), .62, 2.914)
	elif kind == "lamp":
		add_lamp(shape, Vector3(0.,2.06,0.), 1.38, 4.66)
	return shape


static func add_lamp(shape: MeshInstance3D, at: Vector3, strength: float, reach: float) -> void:
	var light := OmniLight3D.new()
	light.set_meta("strength",strength)
	shape.add_child(light)
	light.position = at
	light.light_color = Color("FFA75D")
	light.omni_range = reach
	light.omni_attenuation = 1.12
	light.light_energy = strength * evening
	light.visible = evening > .05
	# Also sweep discarded placement previews when time of day stays fixed.
	if lamps.size() >= _lamp_limit:
		_refresh_lamps()
	lamps.append(weakref(light))


static func add_chimney(shape: MeshInstance3D) -> void:
	if smoke_mesh == null:
		smoke_mat = ShaderMaterial.new()
		smoke_mat.shader = SMOKE
		smoke_mat.set_shader_parameter("evening",evening)
		smoke_mesh = MultiMesh.new()
		smoke_mesh.mesh = mesh_for("effects/mist")
		smoke_mesh.transform_format = MultiMesh.TRANSFORM_3D
		smoke_mesh.instance_count = 8
		for i in smoke_mesh.instance_count:
			smoke_mesh.set_instance_transform(i,Transform3D.IDENTITY)
	var smoke := MultiMeshInstance3D.new()
	smoke.name = "Smoke"
	smoke.multimesh = smoke_mesh
	smoke.material_override = smoke_mat
	smoke.position = Vector3(1.681,4.579,-.596)
	smoke.extra_cull_margin = 1.79
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shape.add_child(smoke)


## Animate a single cottage or shop. Other buildings share its mesh and material.
static func set_open(instance: Node3D, amount: float) -> void:
	if not is_instance_valid(instance):
		return
	if instance is MeshInstance3D and instance.has_meta("bay_entry"):
		instance.set_instance_shader_parameter("door_open",clampf(amount,0.,1.))
		return
	for child in instance.get_children():
		if child is Node3D:
			set_open(child,amount)

