extends MultiMeshInstance3D
## One opaque batch covers the island. Four-metre plots stay planted across
## the whole field. Two-metre plots add density around the player.

const FIELD := Vector2i(48, 40)
const PPM := 4
const FIELD_PLOTS := FIELD / 4
const DETAIL_SIDE := 8
var paint := ShaderMaterial.new()
var _coast: Image
var _clearance: ImageTexture
var _feet := Vector2.INF


func setup(land: Node3D) -> void:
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
	# Only the beach slopes. Encode the small drop to the lip in the same
	# map that clips the blades at the shore and under outdoor furniture.
	var size := FIELD * PPM
	_coast = Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	_coast.fill(Color.WHITE)
	for y in size.y:
		for x in size.x:
			var p := (Vector2(x, y) + Vector2(.5, .5) - Vector2(size)*.5) / PPM
			if absf(p.x) < land.FLAT.x and absf(p.y) < land.FLAT.y: continue
			var level: float = land.ground_height(p)
			_coast.set_pixel(x, y, Color(clampf(1. + level * 7., 0., 1.), 0., 0.))
	_clearance = ImageTexture.create_from_image(_coast)
	paint.set_shader_parameter("clearance", _clearance)


func _plot(rng: RandomNumberGenerator) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Each tuft fans out from one root in three directions. The shoulder
	# vertices make a rounded cap without alpha testing or a second draw.
	const PROFILE := [
		Vector2(-.61,0.), Vector2(.61,0.), Vector2(1.,.58),
		Vector2(.65,.897), Vector2(0.,1.), Vector2(-.65,.897), Vector2(-1.,.58)
	]
	const FACES := [0,1,2, 0,2,6, 6,2,3, 6,3,5, 5,3,4]
	# 184 plots of 12 three-blade tufts cost 33,120 triangles.
	for i in 12:
		var center := Vector2(rng.randf_range(-1.,1.), rng.randf_range(-1.,1.))
		var height := rng.randf_range(.156,.34)
		var turn := rng.randf_range(-PI,PI)
		var tint := rng.randf()
		for blade in 3:
			var stem := Vector2.from_angle(turn + blade*TAU/3. + rng.randf_range(-.28,.28))
			var foot := center + stem * rng.randf_range(.012,.034)
			var side := stem.rotated(.73).orthogonal() * rng.randf_range(.037,.058)
			var length := height * rng.randf_range(.77,1.11)
			var bend := stem * length * rng.randf_range(.26,.51)
			surface.set_uv(foot)
			surface.set_normal(Vector3.UP)
			surface.set_color(Color(tint,rng.randf(),0.))
			var start := (i * 3 + blade) * PROFILE.size()
			for p: Vector2 in PROFILE:
				var at := foot + side * p.x + bend * p.y * p.y
				surface.add_vertex(Vector3(at.x,length*p.y,at.y))
			for index: int in FACES:
				surface.add_index(start + index)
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
