extends Node3D
## A single opaque batch of bent ribbons and five-petal flowers. Only the
## plots crossing the camera's footprint are needed, even on a long walk.

const PLOT := 2.5
const ROWS := 18
const BLADES_PER_TUFT := 5
const DISTANT_BLADES := 2
const SHAPE := [
	Vector2(-1., 0.), Vector2(1., 0.),
	Vector2(-.68, .55), Vector2(.68, .55),
	Vector2(0., 1.),
]

var _grass := MultiMesh.new()
var _paint := ShaderMaterial.new()
var _soil := MeshInstance3D.new()
var _near: ArrayMesh
var _far: ArrayMesh
var _center := Vector2.INF
var _right := Vector2.ZERO
var _half_extents := Vector2.ZERO
var _wind := 0.
var _wake := PackedVector2Array()


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var noise := FastNoiseLite.new()
	noise.seed = 5286
	noise.frequency = .035
	noise.fractal_octaves = 3
	var gusts := ImageTexture.create_from_image(noise.get_seamless_image(256, 256))
	_paint.shader = preload("res://sandbox/field/meadow.gdshader")
	_paint.set_shader_parameter("gusts", gusts)
	_grass.transform_format = MultiMesh.TRANSFORM_3D
	_near = _plot(BLADES_PER_TUFT)
	_far = _plot(DISTANT_BLADES)
	_grass.mesh = _near
	var blades := MultiMeshInstance3D.new()
	blades.multimesh = _grass
	blades.material_override = _paint
	blades.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(blades)

	_soil.mesh = PlaneMesh.new()
	_soil.material_override = _paint
	_soil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_soil)


func set_device_footprints(footprints: PackedVector4Array) -> void:
	var shapes := footprints.duplicate()
	shapes.resize(8)
	_paint.set_shader_parameter("device_footprints", shapes)
	_paint.set_shader_parameter("device_count", footprints.size())


func update_field(delta: float, player: Vector3, view_center: Vector3,
		view_size: Vector2, reduced_motion: bool) -> void:
	var camera := get_viewport().get_camera_3d()
	var axes := camera.global_basis if camera else Basis(Vector3.RIGHT, -.625)
	var center := view_center + axes.z * ((.2 - view_center.y) / axes.z.y)
	var half_extents := Vector2(view_size.x, view_size.y / axes.z.y) * .5
	# The finer ribbons shrink to nothing before we stop submitting them.
	# The two remaining blades of every tuft stay rooted in both meshes.
	var thinning := smoothstep(7.6, 10.5, view_size.y)
	var mesh := _far if thinning >= 1. else _near
	if _grass.mesh != mesh:
		_grass.mesh = mesh
	_paint.set_shader_parameter("thinning", thinning)
	_cover(Vector2(center.x, center.z), Vector2(axes.x.x, axes.x.z), half_extents)

	if not reduced_motion:
		_wind += delta
	_paint.set_shader_parameter("wind_time", _wind)

	# Four following points approximate the path, including turns. Each
	# closes on the point ahead, so a stationary footprint leaves no streak.
	var feet := Vector2(player.x, player.z)
	var trail := 0.
	if _wake.is_empty() or reduced_motion or _wake[0].distance_to(feet) > 1.:
		_wake.resize(5)
		_wake.fill(feet)
	else:
		var recovery := 1. - exp(-5. * delta)
		_wake[0] = feet
		for i in range(1, _wake.size()):
			_wake[i] = _wake[i].lerp(_wake[i - 1], recovery)
			trail = maxf(trail, feet.distance_to(_wake[i]))
	_paint.set_shader_parameter("wake", _wake)
	_paint.set_shader_parameter("trail_length", trail)


func _cover(center: Vector2, right: Vector2, half_extents: Vector2) -> void:
	# Leave room for a blade leaning into the view and for camera travel
	# between refreshes. All roots stay fixed in world space.
	if center.distance_to(_center) + right.distance_to(_right) * half_extents.length() \
			+ half_extents.distance_to(_half_extents) < .55:
		return
	_center = center
	_right = right
	_half_extents = half_extents
	var front := right.orthogonal()
	var pad := PLOT * .5 * (absf(right.x) + absf(right.y)) + 1.65
	var bounds := half_extents + Vector2(pad, pad)
	var radius := bounds.length()
	var first := ((center - Vector2(radius, radius)) / PLOT).ceil()
	var last := ((center + Vector2(radius, radius)) / PLOT).floor()
	var plots: Array[Transform3D] = []
	for z in range(int(first.y), int(last.y) + 1):
		for x in range(int(first.x), int(last.x) + 1):
			var p := Vector2(x, z) * PLOT
			var offset := p - center
			if absf(offset.dot(right)) > bounds.x or absf(offset.dot(front)) > bounds.y:
				continue
			var turn := Basis(Vector3.UP, (hash(Vector2i(x, z)) & 3) * PI * .5)
			plots.append(Transform3D(turn, Vector3(p.x, 0., p.y)))
	if _grass.instance_count < plots.size():
		_grass.instance_count = maxi(64, plots.size() * 2)
	for i in plots.size():
		_grass.set_instance_transform(i, plots[i])
	_grass.visible_instance_count = plots.size()
	var extent := Vector3(radius, 1., radius) + Vector3(PLOT, 0., PLOT)
	_grass.custom_aabb = AABB(Vector3(center.x, 0., center.y) - extent, extent * 2.)
	_soil.position = Vector3(center.x, -.004, center.y)
	_soil.scale = Vector3(radius, 1., radius)


func _plot(blades_per_tuft: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 47233
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_normal(Vector3.UP)
	# UV anchors a whole plant to its root. UV2 describes each ribbon's
	# signed width and height, while alpha distinguishes both blade sizes
	# from the stems and petals (alpha zero).
	var start := 0
	for z in ROWS:
		for x in ROWS:
			var tuft := (Vector2(x + rng.randf(), z + rng.randf()) / ROWS - Vector2(.5, .5)) * PLOT
			var height := rng.randf_range(.29, .43)
			for blade in BLADES_PER_TUFT:
				var angle := blade * 2.4 + rng.randf_range(-.45, .45)
				var foot := tuft + Vector2.from_angle(angle) * rng.randf_range(.012, .095)
				var length := height * rng.randf_range(.73, 1.17)
				# Both meshes consume identical randomness, including skipped blades.
				var alpha := 1. if blade < DISTANT_BLADES else .75
				var seed_color := Color(rng.randf(), rng.randf(), rng.randf(), alpha)
				if blade >= blades_per_tuft:
					continue
				surface.set_uv(foot)
				surface.set_color(seed_color)
				for point in SHAPE:
					surface.set_uv2(point)
					surface.add_vertex(Vector3(foot.x, point.y * length, foot.y))
				for i in SHAPE.size() - 2:
					surface.add_index(start + i)
					surface.add_index(start + i + 1)
					surface.add_index(start + i + 2)
				start += SHAPE.size()
	for z in 5:
		for x in 5:
			var foot := (Vector2(x + rng.randf(), z + rng.randf()) / 5. - Vector2(.5, .5)) * PLOT
			start = _blossom(surface, start, rng, foot)
	return surface.commit()


func _blossom(surface: SurfaceTool, start: int, rng: RandomNumberGenerator, foot: Vector2) -> int:
	var stem := rng.randf_range(.346, .442)
	var width := rng.randf_range(.055, .1)
	var phase := rng.randf() * TAU
	var seed_value := rng.randf()
	surface.set_uv(foot)
	surface.set_color(Color(seed_value, 0., 0., 0.))
	for point in [Vector2(-1., 0.), Vector2(1., 0.), Vector2(-1., 1.), Vector2(1., 1.)]:
		surface.set_uv2(point)
		surface.add_vertex(Vector3(foot.x, point.y * stem, foot.y))
	for i in [0, 1, 2, 1, 2, 3]:
		surface.add_index(start + i)
	start += 4
	surface.set_uv2(Vector2(0., 1.))
	surface.set_color(Color(seed_value, .05, 0., 0.))
	surface.add_vertex(Vector3(foot.x, stem, foot.y))
	# Petals curl upward and fade from a silver throat to a paper-white rim.
	for ring in 2:
		for i in 20:
			var taper := [.61, .82, 1., .82][i % 4] as float
			var reach := taper * (.49 if ring == 0 else 1.)
			var offset := Vector2.from_angle(phase + TAU * i / 20.) * width * reach
			var lift := width * reach * reach * .32
			var fold := [.59, .29, .12, .21][i % 4] as float
			surface.set_color(Color(seed_value, fold if ring == 0 else 1., 0., 0.))
			surface.add_vertex(Vector3(foot.x + offset.x, stem + lift, foot.y + offset.y))
	for i in 20:
		var a := start + 1 + i
		var b := start + 1 + (i + 1) % 20
		for index in [start, a, b, a, b, b + 20, a, b + 20, a + 20]:
			surface.add_index(index)
	return start + 41
