extends Node3D
## Hand props in the otter's unscaled rig space. Each moving piece uses
## one indexed mesh shared across couriers, including the keys and stitches.
const U := preload("res://ui/paint.gd")
const SEA := Color("147979")
const DARK := Color("163e48")
const INK := Color("183149")
const MINT := Color("84e7c1")
const IVORY := Color("fff5d5")
const BRASS := Color("ffc159")
const HONEY := Color("ff9437")
const PEPPER := Color("ed5438")
const OPTIC := Vector3(.0, .411, .107)
static var _meshes := {}
static var _key_disc: CylinderMesh

var lens := MeshInstance3D.new()
var folder := MeshInstance3D.new()
var sheet := MeshInstance3D.new()
var terminal := MeshInstance3D.new()
var lid := MeshInstance3D.new()
var cursor := MeshInstance3D.new()
var check := Node3D.new()
var approve := MeshInstance3D.new()
var decline := MeshInstance3D.new()
var review := MeshInstance3D.new()
var _decline_base := MeshInstance3D.new()
# Keep the paw positions and picking aligned with the separate button meshes.
const PAW_X := .317
const RADIUS := .168
const CAP_Z := .078
const TOP := .092
var review_only := false
var held := 0
var hover := 0
var recoil := .0
var spring := .0
var _key := 0
var _press := .0
var _tool: SurfaceTool


func _init() -> void:
	name = "FieldKit"
	_piece(self, lens, "Lens", _lens)
	_piece(lens, MeshInstance3D.new(), "Glass", _glass)
	_piece(self, folder, "Folder", _folder)
	_piece(folder, sheet, "Sheet", _sheet)
	_piece(self, terminal, "Terminal", _keyboard)
	_piece(terminal, lid, "Lid", _lid)
	_piece(lid, cursor, "Cursor", _cursor)
	check.name = "RequestButtons"
	add_child(check)
	var left := MeshInstance3D.new()
	_piece(check, left, "ButtonBase", _button_base)
	_piece(check, _decline_base, "ButtonBase", _button_base)
	left.position.x = -PAW_X
	_decline_base.position.x = PAW_X
	_piece(left, approve, "Approve", _approve)
	_piece(left, review, "Review", _review)
	_piece(_decline_base, decline, "Decline", _decline)
	for cap in [approve, decline, review]: cap.position.z = CAP_Z
	_request_face(approve,"check",&"worker_tag.approve_face",&"worker_tag.decision_symbol")
	_request_face(decline,"close",&"worker_tag.decline_face",&"worker_tag.decision_symbol")
	_request_face(review,"file",&"worker_tag.review_face",U.GOLD_INK)
	review.hide()
	check.hide()
	lid.position = Vector3(.0, .015, .091)
	cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lens.hide()
	folder.hide()
	terminal.hide()


func present_review(enabled: bool) -> void:
	if review_only == enabled: return
	review_only = enabled
	review.visible = enabled
	approve.visible = not enabled
	_decline_base.visible = not enabled


func _button_base() -> void:
	var r := RADIUS
	_turned(Vector3.ZERO, [[.0,-.077],[r-.018,-.077,INK],[r+.025,-.054,INK],
		[r+.036,-.024,DARK],[r+.036,.039,SEA],[r+.028,.056,BRASS],
		[r+.016,.072,IVORY],[r-.013,.073,IVORY],[.0,.051,INK]],32)


func _cap(side: Color, face: Color, edge: Color) -> void:
	var r := RADIUS
	_turned(Vector3.ZERO,[[r-.01,-.024],[r,.046,side],[r-.006,.065,face],
		[r-.017,.079,edge],[r-.031,.085,face],[.0,TOP,face]],32)


func _approve() -> void:
	_cap(Color("025440"),Color("00bc78"),Color("63f5bd"))


func _decline() -> void:
	_cap(Color("992936"),PEPPER,Color("ffb287"))


func _review() -> void:
	_cap(Color("a6642b"),BRASS,IVORY)


func _request_face(cap: MeshInstance3D, glyph: String, fill: StringName, ink: StringName) -> void:
	if not _key_disc:
		_key_disc = CylinderMesh.new()
		_key_disc.top_radius = .129
		_key_disc.bottom_radius = .129
		_key_disc.height = .002
		_key_disc.radial_segments = 40
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	U.bind_color(paint,^"albedo_color",fill)
	var face := MeshInstance3D.new()
	face.name = "Face"
	face.mesh = _key_disc
	face.material_override = paint
	face.rotation.x = PI / 2.
	face.position.z = TOP + .002
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.add_child(face)
	var mark := Sprite3D.new()
	mark.name = "Symbol"
	mark.pixel_size = .00345
	mark.position.z = TOP + .004
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	U.bind_appearance(mark,^"texture",U.glyph_texture.bind(glyph,ink))
	cap.add_child(mark)


func clicked(positive: bool) -> void:
	_key = 1 if positive else -1
	spring = .29


func animate_keys(dt: float) -> void:
	# A short click still travels all the way down. A held mouse keeps the
	# cap depressed until release, including cancellation outside the rim.
	spring = maxf(.0, spring-dt)
	var down := _key if spring>0. else held
	var age := .29-spring
	if down and down!=_key:
		_press = .0
		_key = down
	if spring>0. and age>.084:
		var release := age-.084
		_press = exp(-24.*release)*cos(40.*release)
	else:
		_press = move_toward(_press,1. if down else .0,dt*24.)
	recoil = maxf(.0,_press)
	approve.position.z = CAP_Z - (.053*_press if _key==1 else .0)
	decline.position.z = CAP_Z - (.053*_press if _key==-1 else .0)
	if not down and hover==1: approve.position.z += .012
	if not down and hover==-1: decline.position.z += .012
	review.position.z = approve.position.z


func _piece(parent: Node3D, part: MeshInstance3D, key: String, build: Callable) -> void:
	if not _meshes.has(key):
		_tool = SurfaceTool.new()
		_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		build.call()
		var paint := StandardMaterial3D.new()
		paint.vertex_color_use_as_albedo = true
		paint.vertex_color_is_srgb = true
		paint.metallic = .24 if key == "Lens" else .045
		paint.roughness = .31 if key == "Lens" else .6
		if key in ["Approve", "Decline", "Review"]:
			paint.roughness = .29
			paint.emission_enabled = true
			paint.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			paint.emission = Color(.56,.56,.56)
		if key == "Glass":
			paint.roughness = .09
			paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			paint.albedo_color.a = .197
		_tool.set_material(paint)
		_tool.generate_normals()
		_tool.index()
		_meshes[key] = _tool.commit()
		_tool = null
	part.mesh = _meshes[key]
	part.name = key
	if key == "Glass": part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)


func _join(a: PackedVector3Array, b: PackedVector3Array, color: Color) -> void:
	_tool.set_color(color)
	for i in a.size():
		var j := (i + 1) % a.size()
		if a[i] != a[j]:
			_tool.add_vertex(a[i])
			_tool.add_vertex(b[j])
			_tool.add_vertex(a[j])
		if b[i] != b[j]:
			_tool.add_vertex(a[i])
			_tool.add_vertex(b[i])
			_tool.add_vertex(b[j])


# Rounded corners around XY, with a rolled lip on both faces. The local
# forward side of a key faces the sky, the back of a sheet faces the reader.
func _tile(center: Vector3, size: Vector3, radius: float, color: Color, spin := Vector3.ZERO, steps := 3) -> void:
	var turn := Basis.from_euler(spin)
	var box := size * .5
	var rim := minf(radius * .53, box.z * .73)
	var profile := PackedVector2Array()
	var centers := PackedVector2Array()
	for i in 4:
		var corner := Vector2(1., 1.).rotated(i * PI * .5)
		corner *= Vector2(box.x - radius, box.y - radius)
		for j in range(steps + 1):
			centers.append(corner)
			profile.append(Vector2.from_angle((i + float(j) / steps) * PI * .5))
	var previous := PackedVector3Array()
	for row: Vector2 in [Vector2(0., -box.z), Vector2(radius - rim, -box.z),
			Vector2(radius, rim - box.z), Vector2(radius, box.z - rim),
			Vector2(radius - rim, box.z), Vector2(.0, box.z)]:
		var points := PackedVector3Array()
		for i in profile.size():
			var coord := centers[i] + profile[i] * row.x if row.x else Vector2.ZERO
			points.append(center + turn * Vector3(coord.x, coord.y, row.y))
		if previous:
			_tool.set_smooth_group(-1 if row.x == 0. or previous[0] == previous[1] else 0)
			_join(previous, points, color)
		previous = points
	_tool.set_smooth_group(0)


func _turned(origin: Vector3, rings: Array, steps: int, axis := Basis.IDENTITY) -> void:
	var previous := PackedVector3Array()
	for row: Array in rings:
		var points := PackedVector3Array()
		for i in steps:
			var p := Vector2.from_angle(TAU * i / steps) * float(row[0])
			points.append(origin + axis * Vector3(p.x, p.y, row[1]))
		if previous: _join(previous, points, row[2])
		previous = points


func _glass() -> void:
	# Tint and edge highlights only. Pip's lens does not request a copy of
	# the framebuffer for screen-space refraction.
	_turned(OPTIC, [[.0,-.009], [.069,-.006,MINT], [.094,-.003,MINT],
		[.094,.003,MINT], [.069,.006,MINT], [.0,.009,MINT]], 36)


func _lens() -> void:
	# Rolled brass rim, sea-green inset, beech handle with a leather grip.
	# Keep the middle open so the reader can see Pip's eye through the lens.
	_turned(OPTIC, [
		[.098,-.02], [.116,-.02, BRASS], [.127,-.012, HONEY], [.127,.012, DARK],
		[.12,.021, BRASS], [.099,.021, BRASS], [.094,.015, IVORY],
		[.094,-.014, SEA], [.098,-.02, DARK]
	], 36)
	_turned(Vector3.ZERO, [
		[.0,-.115], [.032,-.115, HONEY], [.041,-.1, BRASS], [.041,-.08, DARK],
		[.035,.065, SEA], [.035,.086, DARK], [.036,.105, BRASS],
		[.021,.113, HONEY], [.0,.113, BRASS]
	], 16, Basis(Vector3.RIGHT, -PI * .5))
	var ferrule := Vector3(.0,.101,.0)
	var neck := OPTIC - Vector3.UP * .117 - ferrule
	_turned(ferrule, [[.021,.0], [.022,.041,HONEY], [.019,neck.length()-.046,BRASS],
		[.034,neck.length()-.022,BRASS], [.034,neck.length(),DARK], [.0,neck.length(),BRASS]],
		14, Basis(Quaternion(Vector3.BACK, neck.normalized())))
	# Two catches of light on opposite edges read clearly at walking scale.
	for side: float in [-1., 1.]:
		for j in 3:
			var arc := .73 + j * .126
			var point := Vector2.from_angle(arc) * .087 * side
			_tile(OPTIC + Vector3(point.x, point.y, .006), Vector3(.008, .014, .008), .003,
				IVORY, Vector3(.0,.0,arc), 2)


func _folder() -> void:
	# A mustard file jacket folded around three sheets, with raised tabs,
	# a linen index label and stitched seam.
	_tile(Vector3(.0, .0, -.021), Vector3(.428, .26, .013), .025, BRASS)
	_tile(Vector3(-.136, .128, -.021), Vector3(.14,.07,.013), .018, BRASS)
	_tile(Vector3(.004, .021, -.01), Vector3(.402, .243, .009), .007, Color("ffe2a1"))
	_tile(Vector3(-.004, .022, .0), Vector3(.403, .223, .008), .007, IVORY)
	_tile(Vector3(.146,.113,.008), Vector3(.089,.056,.009), .009, SEA)
	_tile(Vector3(.054,.11,.008), Vector3(.073,.055,.009), .009, PEPPER)
	_tile(Vector3(.0,-.04,.036), Vector3(.434, .205, .016), .022, HONEY)
	_tile(Vector3(.0,-.036,.045), Vector3(.428, .19, .012), .02, BRASS)
	_tile(Vector3(.0,-.128,.003), Vector3(.417,.032,.077), .015, HONEY)
	_tile(Vector3(.0,-.03,.053), Vector3(.207,.105,.009), .013, IVORY)
	_tile(Vector3(-.011,-.016,.059), Vector3(.131,.013,.004), .005, DARK)
	_tile(Vector3(-.034,-.044,.059), Vector3(.084,.009,.004), .004, SEA)
	for i in 12:
		_tile(Vector3(-.174 + .031 * i,-.105,.053), Vector3(.018,.004,.003), .002, IVORY, Vector3.ZERO, 1)


func _sheet() -> void:
	_tile(Vector3.ZERO, Vector3(.361,.25,.009), .009, Color("fffff6"))
	for i in 5:
		var line := Vector3(.238 - .023 * (i%3),.009,.002)
		var y := .084 - i * .039
		_tile(Vector3(-.019,y,.005), line, .003, Color("a5cfce"))
		# Lines for the worker to read, visible over their shoulder.
		if i < 3: _tile(Vector3(.013,y,-.005), line, .003, Color("82b2b1"))
	_tile(Vector3(.124,.081,.007), Vector3(.06,.06,.005), .008, MINT)
	_tile(Vector3(.124,.081,.01), Vector3(.035,.01,.003), .004, SEA)


func _keyboard() -> void:
	var up := Vector3(-PI * .5, .0, .0)
	_tile(Vector3.ZERO, Vector3(.448,.209,.04), .03, DARK, up)
	_tile(Vector3(.0,.018,.0), Vector3(.438,.202,.02), .029, SEA, up)
	for row in 3:
		for col in 8:
			var tint := IVORY if col > 0 else MINT
			if col == 7 and row == 2: tint = HONEY
			var at := Vector3(.049 * (col-3.5), .032, .047 - row * .046)
			_tile(at, Vector3(.043,.039,.017), .009, tint, up, 2)
	for side: float in [-1., 1.]:
		_tile(Vector3(side*.146,.03,.088), Vector3(.069,.034,.036), .011, BRASS, up)
	_tile(Vector3(.0,.017,-.082), Vector3(.147,.029,.038), .013, MINT, up)


func _lid() -> void:
	_tile(Vector3(.0,.119,.0), Vector3(.452,.244,.034), .026, SEA)
	_tile(Vector3(.0,.119,-.017), Vector3(.437,.231,.015), .024, DARK)
	_tile(Vector3(.0,.12,-.026), Vector3(.398,.199,.009), .012, INK)
	# A small moving caret and bands of ink suggest rows of text at the
	# scale of the prop. No command arguments or file text go on the mesh.
	for row in 4:
		var y := .179 - .04 * row
		_tile(Vector3(-.155, y, -.032), Vector3(.021,.021,.006), .006, HONEY)
		_tile(Vector3(-.052 + .012 * row, y, -.032), Vector3(.128 + .024 * row,.013,.006), .006, MINT)
		if row < 2:
			_tile(Vector3(.064 + .021 * row, y, -.032), Vector3(.056,.013,.006), .006, IVORY)
	# A terminal prompt stamped into the outer shell faces the camera.
	_tile(Vector3(.0,.12,.019), Vector3(.205,.139,.011), .026, DARK)
	for side: float in [-1., 1.]:
		_tile(Vector3(-.041, .12+side*.019,.028), Vector3(.079,.019,.007), .009,
			IVORY, Vector3(.0,.0,-side*.684))
	_tile(Vector3(.039,.088,.028), Vector3(.068,.019,.007), .008, BRASS)
	_tile(Vector3(-.174,.194,.021), Vector3(.046,.013,.009), .006, MINT)


func _cursor() -> void:
	_tile(Vector3.ZERO, Vector3(.016,.023,.006), .004, IVORY)
