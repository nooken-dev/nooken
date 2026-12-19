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
const _DEFAULT_DYES := {"otter": 0, "fox": 1, "puffin": 4, "red_panda": 2, "rabbit": 3, "owl": 0, "axolotl": 1}

static var _sphere: SphereMesh
static var _ring: TorusMesh
static var _cup: CylinderMesh
static var _band: ArrayMesh
static var _plain_sweater: ArrayMesh


static func tint(row: Array, kind: String, palette: int) -> void:
	var dye: Array = PALETTES[palette]
	row[44] = dye[0] # Sweater and sleeves
	row[47] = dye[1]
	row[45] = dye[2] if kind in ["otter", "puffin"] else dye[1]
	row[46] = dye[2] # Finishing stitches
	row[2] = dye[2] # Cuffs and hem piping
	row[3] = dye[3]
	if kind == "otter":
		row[38] = dye[2] # Bib
		row[57] = dye[1]
		row[63] = dye[0]
		row[40] = dye[3]
	elif kind == "puffin":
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
	_prepare_meshes()
	var colors: Array = PALETTES[palette if palette >= 0 else _DEFAULT_DYES[kind]]
	var cloth := _material(Color(colors[0]))
	var seam := _material(Color(colors[1]))
	var piping := _material(Color(colors[2]))
	var brass := _material(Color(colors[3]), .38, .42)
	var piece := Node3D.new()
	match accessory:
		SCARF: _scarf(piece, kind, seam, piping, brass)
		SPECTACLES: _spectacles(piece, kind, seam, brass)
		BERET: _beret(piece, kind, cloth, seam, brass)
		HEADSET: _headset(piece, kind, cloth, seam, piping)
	return piece


static func _prepare_meshes() -> void:
	if _sphere: return
	_sphere = SphereMesh.new()
	_sphere.radial_segments = 20
	_sphere.rings = 12
	_ring = TorusMesh.new()
	_ring.inner_radius = .68
	_ring.outer_radius = 1.
	_ring.rings = 30
	_ring.ring_segments = 10
	_cup = CylinderMesh.new()
	_cup.top_radius = 1.
	_cup.bottom_radius = 1.
	_cup.height = 1.
	_cup.radial_segments = 20
	_cup.rings = 1
	_band = _headband()


static func _material(color: Color, roughness := .88, metal := .0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metal
	return material


static func _mount(parent: Node3D, mesh: Mesh, material: Material, at: Vector3,
		shape: Vector3, angle := Vector3.ZERO) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = at
	part.rotation = angle
	part.scale = shape
	parent.add_child(part)


static func _scarf(piece: Node3D, kind: String, seam: Material, piping: Material, pin: Material) -> void:
	piece.name = &"Scarf"
	var puffin := kind == "puffin"
	var collar := Vector3(0., .36, .012)
	_mount(piece, _ring, piping, collar, Vector3(.254, .29, .248 if puffin else .229))
	_mount(piece, _ring, seam, collar - Vector3.UP * .036, Vector3(.251, .082, .246 if puffin else .227))
	var knot := Vector3(.095, .334, .237 if puffin else .217)
	_mount(piece, _sphere, seam, knot, Vector3(.135, .102, .118), Vector3(0., .12, .19))
	_mount(piece, _sphere, piping, knot + Vector3(.028, -.107, .025), Vector3(.088, .196, .045), Vector3(-.08, 0., .21))
	_mount(piece, _sphere, seam, knot + Vector3(-.042, -.089, .031), Vector3(.073, .173, .043), Vector3(-.09, 0., -.32))
	_mount(piece, _sphere, pin, knot + Vector3(.008, .012, .057), Vector3(.044, .044, .016))


static func _spectacles(piece: Node3D, kind: String, seam: Material, brass: Material) -> void:
	piece.name = &"Spectacles"
	var axolotl := kind == "axolotl"
	var eyes_y := .35 if axolotl or kind == "red_panda" else .36
	var front := .402 if kind == "puffin" else (.36 if axolotl else .380)
	var spacing := .188 if axolotl else .166
	for side in [-1., 1.]:
		var at := Vector3(side * spacing, eyes_y, front)
		_mount(piece, _ring, seam, at, Vector3(.122, .083, .113), Vector3(PI / 2., side * .14, 0.))
		_mount(piece, _sphere, brass, at + Vector3(side * .107, .010, .004), Vector3(.038, .031, .034))
		_mount(piece, _sphere, seam, at + Vector3(side * .141, .019, -.064),
			Vector3(.028, .033, .172), Vector3(.02, -side * .48, 0.))
	_mount(piece, _sphere, brass, Vector3(0., eyes_y + .035, front + .002), Vector3(.17 if axolotl else .13, .033, .035))


static func _beret(piece: Node3D, kind: String, cloth: Material, seam: Material, pin: Material) -> void:
	piece.name = &"Beret"
	var high := .672 if kind == "puffin" else .645 if kind == "otter" else .633
	var tilt := Vector3(.10, -.24, -.23)
	var crown := Vector3(.036, high, .026)
	_mount(piece, _sphere, seam, crown, Vector3(.456, .131, .371), tilt)
	_mount(piece, _sphere, cloth, crown + Vector3(.039, .066, .004), Vector3(.522, .169, .429), tilt)
	_mount(piece, _sphere, seam, crown + Vector3(.066, .141, -.011), Vector3(.069, .069, .061), tilt)
	_mount(piece, _sphere, pin, crown + Vector3(-.095, .019, .179), Vector3(.065, .055, .022), tilt)


static func _headset(piece: Node3D, kind: String, cloth: Material, seam: Material, piping: Material) -> void:
	piece.name = &"Headset"
	var axolotl := kind == "axolotl"
	var width := .447 if kind in ["puffin", "red_panda", "axolotl"] else .421
	var forward := .074 if axolotl else .0
	var offset := Vector3(0., 0., forward)
	var lift := Vector3.UP * .046 if axolotl else Vector3.ZERO
	_mount(piece, _band, seam, offset + lift, Vector3(width / .421, .87 if axolotl else 1., 1.))
	for side in [-1., 1.]:
		var cup := Vector3(side * width, .339, -.052) + offset
		_mount(piece, _sphere, seam, cup, Vector3(.129, .266, .231))
		_mount(piece, _cup, cloth, cup + Vector3(side * .055, .007, 0.),
			Vector3(.104, .043, .091), Vector3(0., 0., PI / 2.))
		_mount(piece, _sphere, piping, cup + Vector3(side * .082, .013, .016), Vector3(.025, .086, .083))
	_mount(piece, _sphere, seam, Vector3(.347, .26, .096) + offset, Vector3(.042, .041, .315), Vector3(.43, -.47, 0.))
	_mount(piece, _sphere, piping, Vector3(.283, .197, .222) + offset, Vector3(.072, .053, .063))


# Sweep the headband as one surface. The ends extend into the padded cups.
static func _headband() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 24:
		var before := PI * i / 24.
		var after := PI * (i + 1) / 24.
		for j in 8:
			var outer := TAU * j / 8.
			var inner := TAU * (j + 1) / 8.
			_band_vertex(tool, before, outer)
			_band_vertex(tool, before, inner)
			_band_vertex(tool, after, outer)
			_band_vertex(tool, before, inner)
			_band_vertex(tool, after, inner)
			_band_vertex(tool, after, outer)
	tool.index()
	return tool.commit()


static func _band_vertex(tool: SurfaceTool, around: float, cross_section: float) -> void:
	var axis := Vector3(cos(around), sin(around), 0.)
	var normal := axis * cos(cross_section) + Vector3.BACK * sin(cross_section)
	var center := Vector3(0., .355, -.09) + axis * Vector3(.421, .404, 0.)
	tool.set_normal(normal)
	tool.add_vertex(center + normal * Vector3(.029, .029, .046))
