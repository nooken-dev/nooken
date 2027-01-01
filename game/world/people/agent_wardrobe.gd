extends RefCounted
## The animal rigs share their pose and the UV2 fabric atlas. These layers
## fit the existing clothes, neck and head without adding animated joints.

enum { DEFAULT, SCARF, SPECTACLES, BERET, HEADSET, COUNT }
const PALETTE_COUNT := 8

# Coat, facing, piping and small details. The warm contrast on each lining
# keeps cuffs and accessories readable against the main dye at island scale.
const PALETTES := [
	["168c82", "1e5558", "99e5cb", "ffd493"], # Lagoon
	["406fcb", "2a457e", "a9d8ff", "ffe694"], # Cobalt
	["d45d43", "843e38", "ffc48d", "fff2c0"], # Persimmon
	["8959bb", "54366f", "d9b9fa", "f5d394"], # Heather
	["d59a28", "8b5c25", "ffe184", "fff1c2"], # Buttercup
	["be5b8b", "73395e", "ffd0e6", "f3e9ae"], # Rose
	["548847", "365d45", "c4e58f", "ffdf9f"], # Fern
	["526b7c", "344553", "b6d1e3", "ffba87"], # Slate
]
const ACCENTS := [Color("146c65"), Color("2e56a0"), Color("9b422c"), Color("6a4194"),
	Color("855a14"), Color("93416a"), Color("3b6537"), Color("435c70")]
const _DEFAULT_DYES := {"otter": 0, "fox": 1, "auk": 4, "red_panda": 2, "rabbit": 3, "owl": 0, "axolotl": 1, "bramble": 3}

const _WORKSHOP := preload("res://world/people/worker_meshes.gd")
const _OUTFITS := preload("res://world/people/agent_wardrobe.glb")
const _FABRIC := preload("res://world/people/fabric.gdshader")
const FabricPaint := preload("res://assets/shaders/paint_material.gd")
const _NAMES := [&"", &"Scarf", &"Spectacles", &"Beret", &"Headset"]
const _DYE_SLOTS := [0, 1, 2, 21]

static var _meshes: Dictionary[StringName, Mesh] = {}
static var _materials: Dictionary[int, ShaderMaterial] = {}
static var _plain_sweater: ArrayMesh


static func tint(row: Array, kind: String, palette: int) -> void:
	var dye: Array = PALETTES[palette]
	row[44] = dye[0] # Sweater and sleeves
	row[47] = dye[1]
	row[45] = dye[2] if kind in ["otter", "auk"] else dye[1]
	row[46] = dye[2] # Finishing stitches
	row[2] = dye[2] # Cuffs and hem piping
	row[3] = dye[3]
	if kind == "otter":
		row[38] = dye[2] # Bib
		row[57] = dye[1]
		row[63] = dye[0]
		row[40] = dye[3]
	elif kind == "auk":
		row[38] = dye[0] # Sailor jacket
		row[39] = dye[1]
		row[40] = dye[2]
		row[36] = dye[1]


static func plain_sweater(source: ArrayMesh) -> ArrayMesh:
	if _plain_sweater: return _plain_sweater
	# The rabbit's white dye slot on the torso is used entirely by the T3
	# embroidery. Clear the stitches and their baked shade on the knit layer.
	const EMBROIDERY := 18
	const KNIT := 44
	_plain_sweater = ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var swatches: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var original: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var plain := PackedInt32Array()
		for i in range(0, original.size(), 3):
			if floori(swatches[original[i]].x * 64.) == EMBROIDERY: continue
			plain.append(original[i])
			plain.append(original[i + 1])
			plain.append(original[i + 2])
		for i in points.size():
			var p := points[i]
			if floori(swatches[i].x * 64.) == KNIT and absf(p.x) < .15 and absf(p.z) > .145 and p.y > .05 and p.y < .245:
				swatches[i].y = maxf(swatches[i].y, .64)
		arrays[Mesh.ARRAY_TEX_UV2] = swatches
		arrays[Mesh.ARRAY_INDEX] = plain
		_plain_sweater.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _plain_sweater


static func make(kind: String, accessory: int, palette: int) -> Node3D:
	if accessory == DEFAULT: return Node3D.new()
	if _meshes.is_empty(): _meshes = _WORKSHOP.collect(_OUTFITS)
	var piece := MeshInstance3D.new()
	piece.name = _NAMES[accessory]
	piece.mesh = _meshes[piece.name]
	piece.material_override = _material(palette if palette >= 0 else _DEFAULT_DYES[kind])
	piece.lod_bias = 3.
	# Fit to the existing head and body sockets, including the owl's deep
	# eye sockets and the auk's bill, without copying or editing the mesh.
	match accessory:
		SCARF:
			piece.position.y = .007
			if kind == "auk": piece.scale.z = 1.081
		SPECTACLES:
			piece.position.z = .008
			match kind:
				"owl":
					piece.position = Vector3(0., -.018, .043)
					piece.scale.y = 1.05
				"auk": piece.position.z = .041
				"axolotl":
					piece.position = Vector3(0., -.010, -.020)
					piece.scale.x = 1.13
				"red_panda": piece.position.y = -.010
		BERET:
			match kind:
				"auk", "owl": piece.position.y = .039
				"fox": piece.position.y = .042
				"otter": piece.position.y = .022
				"red_panda": piece.position.y = .023
				"rabbit": piece.position.y = .013
		HEADSET:
			if kind in ["auk", "red_panda", "axolotl"]: piece.scale.x = 1.062
			if kind == "rabbit": piece.scale.x = .928
			if kind in ["rabbit", "owl"]: piece.scale.y = .94
			if kind == "axolotl":
				piece.scale.y = .87
				piece.position = Vector3(0., .046, .032)
	return piece


static func _material(palette: int) -> ShaderMaterial:
	if _materials.has(palette): return _materials[palette]
	# UV2 carries a fabric slot and baked occlusion, just like the coats.
	# Slot 21 receives the brass response from fabric.gdshader.
	var row := Image.create(64, 1, false, Image.FORMAT_RGBA8)
	for i in _DYE_SLOTS.size():
		row.set_pixel(_DYE_SLOTS[i], 0, Color(PALETTES[palette][i]))
	var paint := FabricPaint.new(_FABRIC)
	paint.set_shader_parameter(&"swatches", ImageTexture.create_from_image(row))
	_materials[palette] = paint
	return paint
