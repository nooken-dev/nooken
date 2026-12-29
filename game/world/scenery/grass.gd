extends MultiMeshInstance3D
## One opaque batch covers the island. Four-metre plots stay planted across
## the whole field. Two-metre plots add density around the player.

const FIELD := Vector2i(48, 40)
const PPM := 4
const FIELD_PLOTS := FIELD / 4
const DETAIL_SIDE := 8
var paint := ShaderMaterial.new()
# All regions use the same meadow. Only layout's copy gets furniture cutouts.
var _coast: Image = preload("res://world/scenery/grass_coast.res")
var _clearance: ImageTexture
var _feet := Vector2.INF
var _preview: ImageTexture


func setup(_land: Node3D) -> void:
	name = "Grass"
	paint.shader = preload("res://world/scenery/grass.gdshader")
	paint.set_shader_parameter("span", 2. * DETAIL_SIDE)
	var field_count := FIELD_PLOTS.x * FIELD_PLOTS.y
	paint.set_shader_parameter("field_count", field_count)
	material_override = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var rng := RandomNumberGenerator.new()
	rng.seed = 78013
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _plot(rng)
	multimesh.instance_count = field_count + DETAIL_SIDE * DETAIL_SIDE
	for i in multimesh.instance_count:
		var turn := Basis(Vector3.UP, rng.randi_range(0, 3) * PI * .5)
		var at: Vector3
		if i < field_count:
			var cell := Vector2(i % FIELD_PLOTS.x, floori(float(i) / FIELD_PLOTS.x))
			var center := (cell + Vector2(.5,.5)) * 4. - Vector2(FIELD) * .5
			at = Vector3(center.x, 0., center.y)
			turn = turn.scaled(Vector3(2.,1.,2.))
		else:
			var index := i - field_count
			at = Vector3(index % DETAIL_SIDE, 0., floori(float(index) / DETAIL_SIDE)) * 2.
		multimesh.set_instance_transform(i, Transform3D(turn, at))
	multimesh.custom_aabb = AABB(Vector3(-24., -.3, -20.), Vector3(48., 1., 40.))
	_clearance = ImageTexture.create_from_image(_coast)
	paint.set_shader_parameter("clearance", _clearance)


func _plot(rng: RandomNumberGenerator) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# One triangle per blade keeps all 34,040 blades in a single batch.
	# Extend the point beyond the blade so the shader can cut a curved cap.
	const APEX := 1.35
	for i in 37:
		var center := Vector2(rng.randf_range(-1.,1.), rng.randf_range(-1.,1.))
		var height := rng.randf_range(.19,.397)
		var lean := rng.randf_range(-.22,.33)
		for blade in 5:
			var angle := blade * 2.4 + rng.randf_range(-.48,.48)
			var stem := Vector2.from_angle(angle)
			var foot := center + stem * rng.randf_range(.018,.14)
			var side := stem.orthogonal() * rng.randf_range(.025,.048)
			var length := height * rng.randf_range(.67,1.18)
			var tip := foot + (stem * .31 + Vector2(lean,.04)) * length * APEX
			surface.set_uv(foot)
			surface.set_normal(Vector3.UP)
			surface.set_color(Color(rng.randf(),rng.randf(),0.))
			surface.set_uv2(Vector2(-1.,0.))
			surface.add_vertex(Vector3(foot.x-side.x,0.,foot.y-side.y))
			surface.set_uv2(Vector2(1.,0.))
			surface.add_vertex(Vector3(foot.x+side.x,0.,foot.y+side.y))
			surface.set_uv2(Vector2(0.,APEX))
			surface.add_vertex(Vector3(tip.x,length*APEX,tip.y))
	return surface.commit()


func layout(tiles: Texture2D, boxes: Dictionary) -> void:
	paint.set_shader_parameter("paths", tiles)
	var map := _coast.duplicate() as Image
	for item: Dictionary in boxes.values():
		if not item.packed and item.kind in ["pear_tree","cherry_tree","fir","palm","bush","rock","flowers"]:
			continue
		var box: AABB = item.inv.affine_inverse() * item.box
		if box.position.y > .25: continue
		var start := Vector2(box.position.x, box.position.z) + Vector2(FIELD)*.5
		var area := Rect2(start * PPM, Vector2(box.size.x, box.size.z) * PPM)
		map.fill_rect(Rect2i(Vector2i(area.position.floor()), Vector2i(area.size.ceil()) + Vector2i.ONE), Color.BLACK)
	_clearance.update(map)


func step_at(at: Vector2) -> void:
	if at != _feet:
		_feet = at
		paint.set_shader_parameter("feet", at)


func clear_preview() -> void:
	if _preview:
		paint.set_shader_parameter("preview_count", 0)


func preview(footprints: Array[MeshInstance3D]) -> void:
	if footprints.is_empty():
		clear_preview()
		return
	# Two texels per piece let a selection keep its individual rotated
	# footprints, including gaps, without repainting the meadow clearance.
	var boxes := PackedVector4Array()
	for footprint in footprints:
		var pose := footprint.global_transform
		var half_size: Vector2 = footprint.mesh.size * .5
		boxes.append(Vector4(pose.origin.x, pose.origin.z, half_size.x, half_size.y))
		boxes.append(Vector4(pose.basis.x.x, pose.basis.x.z, pose.basis.z.x, pose.basis.z.z))
	var image := Image.create_from_data(2, footprints.size(), false, Image.FORMAT_RGBAF, boxes.to_byte_array())
	if not _preview or _preview.get_height() != footprints.size():
		_preview = ImageTexture.create_from_image(image)
		paint.set_shader_parameter("preview_boxes", _preview)
	else:
		_preview.update(image)
	paint.set_shader_parameter("preview_count", footprints.size())
