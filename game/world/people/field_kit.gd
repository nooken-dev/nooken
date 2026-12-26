extends Node3D
## Hand props in the otter's unscaled rig space. Each moving piece uses
## one indexed mesh shared across couriers, including the keys and stitches.
const U := preload("res://ui/paint.gd")
const Workshop := preload("res://world/people/worker_meshes.gd")
const TOOLS := preload("res://world/people/field_kit.glb")
const OPTIC := Vector3(.0, .411, .107)
static var _meshes: Dictionary[StringName, Mesh] = {}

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


func _init() -> void:
	name = "FieldKit"
	if _meshes.is_empty(): _prepare()
	_piece(self, lens, "Lens")
	_piece(lens, MeshInstance3D.new(), "Glass")
	_piece(self, folder, "Folder")
	_piece(folder, sheet, "Sheet")
	_piece(self, terminal, "Terminal")
	_piece(terminal, lid, "Lid")
	_piece(lid, cursor, "Cursor")
	check.name = "RequestButtons"
	add_child(check)
	var left := MeshInstance3D.new()
	_piece(check, left, "ButtonBase")
	_piece(check, _decline_base, "ButtonBase")
	left.position.x = -PAW_X
	_decline_base.position.x = PAW_X
	_piece(left, approve, "Approve")
	_piece(left, review, "Review")
	_piece(_decline_base, decline, "Decline")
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


func _request_face(cap: MeshInstance3D, glyph: String, fill: StringName, ink: StringName) -> void:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	U.bind_color(paint,^"albedo_color",fill)
	var face := MeshInstance3D.new()
	face.name = "Face"
	face.mesh = _meshes[&"KeyFace"]
	face.material_override = paint
	face.position.z = TOP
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


static func _prepare() -> void:
	_meshes = Workshop.collect(TOOLS)
	for key in _meshes:
		if key == &"KeyFace": continue # Live theme colour per request
		var paint := StandardMaterial3D.new()
		paint.vertex_color_use_as_albedo = true
		paint.metallic = .24 if key == &"Lens" else .045
		paint.roughness = .31 if key == &"Lens" else .6
		if key in [&"Approve", &"Decline", &"Review"]:
			paint.roughness = .29
			paint.emission_enabled = true
			paint.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			paint.emission = Color(.56,.56,.56)
		if key == &"Glass":
			paint.roughness = .09
			paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			paint.albedo_color.a = .197
		_meshes[key].surface_set_material(0, paint)


func _piece(parent: Node3D, part: MeshInstance3D, key: StringName) -> void:
	part.mesh = _meshes[key]
	part.name = key
	if key == &"Glass": part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
