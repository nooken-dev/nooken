## Run with verify.mjs. Tests the actual imported Godot meshes, including
## coordinate conversion, import quantisation and material selectors.
extends SceneTree

const Kit := preload("res://features/objects/kit.gd")
const TYPES := [
	"wall", "window", "door", "arch", "gate", "roof", "desk", "computer",
	"keyboard", "tv", "frame", "wall_frame", "printer", "usb", "lamp_desk",
	"link", "radio", "case", "basket", "shelf", "plant", "sofa", "chair",
	"bed", "table", "rug", "photo", "tape", "disc", "paper", "code", "archive",
	"fan", "hub",
]
const SCREENS := ["tv", "computer", "photo", "frame", "wall_frame", "hub", "printer"]
const PARTS := {
	"case": ["Lid"], "disc": ["Record"], "fan": ["Rotor"], "hub": ["Indicator"],
	"printer": ["Carriage", "Bed", "Rails", "Glass", "Dock0", "Dock1", "Dock2", "Dock3",
		"Tube0", "Tube1", "Tube2", "Tube3", "Spool0", "Spool1", "Spool2", "Spool3"],
}
const SLOP := .003
const U1_SCALE := 1.36 / 1.46
var failures := 0
var checks := 0
var triangles := 0
var meshes := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass the catalogue path after --")
		quit(1)
		return
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	for kind: String in TYPES:
		if not catalog.has(kind):
			_check(false, "Missing catalogue entry for " + kind)
			continue
		var obj: Node3D = Kit.make(kind)
		_check(obj.has_node("Craft"), "Missing root mesh for " + kind)
		_dimensions(kind, obj, catalog[kind].size)
		_materials(kind, obj)
		for part: String in PARTS.get(kind, []):
			_check(obj.get_node_or_null(part) is MeshInstance3D, "%s lost %s" % [kind, part])
		match kind:
			"door", "gate", "arch":
				_clearance(kind, obj)
			"roof":
				_roofs(obj)
			"printer":
				_print_travel(obj)
				_printer_faces(obj.get_node("Craft"))
			"keyboard":
				_caps(obj)
			"case":
				var lid: MeshInstance3D = obj.get_node("Lid")
				lid.rotation.x = -1.78
				_check((lid.transform * lid.get_aabb()).end.y > 1., "Lid did not rise")
			"fan":
				var rotor: MeshInstance3D = obj.get_node("Rotor")
				var max_r := 0.
				for p: Vector3 in rotor.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					max_r = maxf(max_r, Vector2(p.x,p.y).length())
				_check(max_r < .277, "Fan strikes the guard")
		obj.free()
	print("Object verification: %s checks, %s failures, %s kinds, %s surfaces, %s full-detail triangles" %
		[checks, failures, TYPES.size(), meshes, triangles])
	quit(0 if failures == 0 else 1)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		push_error(why)
		failures += 1

func _dimensions(kind: String, obj: Node3D, dims: Array) -> void:
	var bounds := AABB()
	for m: MeshInstance3D in obj.get_children():
		var a := m.transform * m.get_aabb()
		bounds = a if not bounds.has_surface() else bounds.merge(a)
		var data := m.mesh.surface_get_arrays(0)
		triangles += (data[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		meshes += m.mesh.get_surface_count()
		_check(m.mesh.get_surface_count() == 1, kind + " has unbatched surfaces")
		if m.name != &"Screen":
			var valid := true
			var winding := false
			var reel := kind == "printer" and m.name.begins_with("Spool")
			for uv: Vector2 in data[Mesh.ARRAY_TEX_UV]:
				if reel and uv.y >= 20. and uv.y < 21. and uv.x >= 0. and uv.x < 1.:
					winding = true
				elif not uv.is_finite() or uv.x < 0. or uv.y < 0. or uv.x >= 21. or uv.y >= 20.:
					valid = false
			_check(valid and (not reel or winding) and data[Mesh.ARRAY_COLOR] != null,
				"Invalid material data on %s/%s" % [kind, m.name])
	var centre := Vector3(0.,dims[2]*.5,0.)
	var extent := Vector3(dims[0],dims[2],dims[1])*.5
	if kind == "printer":
		_check(AABB(centre-extent,extent*2.).grow(SLOP).encloses(bounds), "U1 exceeds its furniture reservation")
		# Visible clearances of 587 × 499 × 730 mm. The catalogue also allows room for placement.
		extent = Vector3(1.174, 1.46, .998) * U1_SCALE * .5
	var err := (bounds.position-(centre-extent)).abs().max((bounds.end-(centre+extent)).abs())
	_check(err[err.max_axis_index()] < SLOP, "%s bounds %s differ from %s" % [kind,bounds,dims])

func _materials(kind: String, obj: Node3D) -> void:
	var token := StandardMaterial3D.new()
	var extra := MeshInstance3D.new()
	extra.name = "ContactTest"
	extra.material_override = token
	obj.add_child(extra)
	var screen := obj.get_node_or_null("Screen") as MeshInstance3D
	_check((screen != null) == (kind in SCREENS), "Unexpected screen contract for " + kind)
	if screen:
		var arrays := screen.mesh.surface_get_arrays(0)
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var size: Vector2 = screen.mesh.size
		for i in points.size():
			var expected := Vector2(.5 + points[i].x / size.x, .5 - points[i].y / size.y)
			_check(uv[i].distance_to(expected) < .0001 and normals[i].z > .99,
				"Flipped display UV on " + kind)
		screen.material_override = token
	var variants := {}
	for style in 6:
		Kit.set_style(obj,style)
		var glaze: ShaderMaterial = obj.get_node("Craft").material_override
		variants[glaze] = true
		_check(glaze != null and glaze.get_shader_parameter("dyes").size() == 21, "Palette on " + kind)
	_check(variants.size() == 6, "Styles aliased on " + kind)
	_check(extra.material_override == token, "Restyle replaced external geometry on " + kind)
	if screen:
		_check(screen.material_override == token, "Restyle replaced active media on " + kind)
		screen.material_override = null
		_check(screen.get_active_material(0) != null, "No idle picture on " + kind)
	extra.free()

func _clearance(kind: String, obj: Node3D) -> void:
	if kind != "arch":
		for j in 41:
			Kit.set_open(obj,j/40.)
			var tracks: Array[AABB] = []
			for side: String in ["Left","Right"]:
				for i in 3:
					var leaf: MeshInstance3D = obj.get_node(side+str(i))
					var bb := leaf.transform * leaf.get_aabb()
					_check(bb.position.z > -.0555 and bb.end.z < .0555, kind + " strikes pocket face")
					_check(bb.position.x > -.966 and bb.end.x < .966, kind + " strikes end stop")
					for other in tracks:
						_check(not other.intersects(bb), kind + " leaves intersect")
					tracks.append(bb)
	# Conservatively test every triangle, including the header, fanlight and
	# trim. An AABB straddling the opening would indicate a possible obstruction.
	for m: MeshInstance3D in obj.get_children():
		var data := m.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = m.transform * (data[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		var idx: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var blocked := 0
		for i in range(0, idx.size(), 3):
			var a := vertices[idx[i]]
			var b := vertices[idx[i+1]]
			var c := vertices[idx[i+2]]
			var low := a.min(b).min(c)
			var high := a.max(b).max(c)
			if low.y < 2.1199 and low.x < .6979 and high.x > -.6979:
				blocked += 1
		_check(blocked == 0, "%s/%s obstructs opening with %d triangles" % [kind,m.name,blocked])

func _roofs(obj: Node3D) -> void:
	var node: MeshInstance3D = obj.get_node("Craft")
	var shared := {}
	for mask in 16:
		Kit.set_roof_edges(obj,mask)
		shared[node.mesh] = true
		var points: PackedVector3Array = node.transform * (node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		var box := node.transform * node.get_aabb()
		_check(box.size.distance_to(Vector3(2.,.71,2.)) < .002, "Roof footprint %d" % mask)
		for edge in 4:
			var peak := -1.
			var orient := Basis(Vector3.UP, -PI*.5*edge)
			for v in points:
				var p := orient*v
				if p.z > .879 and absf(p.x) < .27:
					peak = maxf(peak,p.y)
			var exposed := (mask & (1<<edge)) != 0
			_check(peak > .05 and ((peak < .38) == exposed), "Roof mask %d edge %d" % [mask,edge])
	_check(shared.size()==6, "Roof variants are not shared")

func _print_travel(obj: Node3D) -> void:
	var head: MeshInstance3D = obj.get_node("Carriage")
	var bed: MeshInstance3D = obj.get_node("Bed")
	var docks: Array[MeshInstance3D] = []
	for i in 4:
		docks.append(obj.get_node("Dock%d" % i))
	bed.position.y = .655 * U1_SCALE
	var plate_top := (bed.transform * bed.get_aabb()).end.y
	for x in [-.27,.27]:
		for z in [-.27,.27]:
			head.position.x = bed.position.x + x * U1_SCALE
			head.position.z = bed.position.z + z * U1_SCALE
			for tool in docks:
				var head_box := head.transform * head.get_aabb().merge(tool.get_aabb())
				for neighbour in docks:
					if neighbour != tool:
						_check(not head_box.intersects(neighbour.transform * neighbour.get_aabb()), "Carriage strikes dock")
				_check(head_box.end.z < .4195 * U1_SCALE, "Carriage strikes the front bezel")
				_check(head_box.position.y > plate_top, "Head strikes build plate")
				_check(absf(head_box.position.y - .668 * U1_SCALE) < .001, "Printer nozzle height changed")

func _printer_faces(body: MeshInstance3D) -> void:
	var data := body.mesh.surface_get_arrays(0)
	var points := body.transform * (data[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var probes := [
		[Vector3(.065, 2., .440 * U1_SCALE), Vector3.DOWN, 2. - .894 * U1_SCALE, "top rim"],
	]
	for side in [-1., 1.]:
		var inward := Vector3(-side, 0., 0.)
		probes.append([Vector3(side, .563 * U1_SCALE, .4285 * U1_SCALE),
			inward, 1. - .411 * U1_SCALE, "front and side seam"])
		for spool in 2:
			for offset in [Vector2(.003, .005), Vector2(.014, -.007), Vector2(.028, .010)]:
				var origin := Vector3(side, (.232 + spool*.410 + offset.x) * U1_SCALE,
					(.014 + spool*.054 + offset.y) * U1_SCALE)
				probes.append([origin, inward, 1. - .58 * U1_SCALE, "spool holder"])
	for probe: Array in probes:
		var origin: Vector3 = probe[0]
		var direction: Vector3 = probe[1]
		var nearest := INF
		var hits := 0
		for i in range(0, indices.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(origin, direction,
				points[indices[i]], points[indices[i+1]], points[indices[i+2]])
			if hit == null: continue
			var depth: float = (hit - origin).dot(direction)
			if depth < nearest - .00002:
				nearest = depth
				hits = 1
			elif absf(depth - nearest) < .00002:
				hits += 1
		_check(nearest < probe[2] and hits == 1, "Printer must have one exposed face at the %s" % probe[3])

func _caps(obj: Node3D) -> void:
	Kit.set_style(obj,0)
	var sibling := Kit.make("keyboard",0)
	var body: MeshInstance3D = obj.get_node("Craft")
	var original: ShaderMaterial = body.material_override
	var baseline: PackedColorArray = original.get_shader_parameter("dyes").duplicate()
	var slots := {}
	for uv: Vector2 in body.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]:
		slots[int(uv.x)] = true
	_check(slots.has_all([15,16,17,18,19,20]), "Missing per-group legend slots")
	for code in 216:
		var selected := Vector3i(code%6,(code/6)%6,code/36)
		Kit.keycaps(obj,selected.x,selected.y,selected.z)
		var dyes: PackedColorArray = body.material_override.get_shader_parameter("dyes")
		var match_ok := dyes.slice(0,15) == baseline.slice(0,15)
		for group in 3:
			var source: PackedStringArray = Kit.DYES[selected[group]].split(" ")
			var swatch := Kit.keycap_color(group,selected[group])
			match_ok = match_ok and swatch.to_html(false)==source[15+group]
			match_ok = match_ok and swatch.to_html(false)==dyes[15+group].linear_to_srgb().to_html(false)
			match_ok = match_ok and dyes[18+group].linear_to_srgb().to_html(false)==source[18+group]
		_check(match_ok,"Keyboard mix changed case or lost ink: %s" % selected)
	_check(sibling.get_node("Craft").material_override.get_shader_parameter("dyes")==baseline,
		"Mixed keyboard changed shared palette")
	Kit.keycaps(obj,0,0,0)
	_check(body.material_override == original, "Keyboard could not return to stock material")
	sibling.free()

