extends Node3D
## A fixed floor. The meadow adds one opaque batch of bent blades
## and flowers around the camera focus.

signal ground_changed

const Config := preload("res://config/game_config.gd")
const Navigation := preload("res://sandbox/navigation.gd")
const STYLES := ["panels", "grid", "grass", "plaza", "dusk"]
const PLOT := 2.5
const ROWS := 18
const BLADES_PER_TUFT := 5
const DISTANT_BLADES := 2
const DETAIL_RADIUS := 16.
const GRASS_HEIGHT := .55
const FOOTPRINT_PADDING := 1.1
const DEVICE_LIMIT := 8
const SHAPE := [
	Vector2(-1., 0.), Vector2(1., 0.),
	Vector2(-.68, .55), Vector2(.68, .55),
	Vector2(0., 1.),
]

var ground_style := "panels"
var ground_material: ShaderMaterial:
	get: return _soil.material_override as ShaderMaterial
var _studio := ShaderMaterial.new()
var _builder_view := false
var _plan: ShaderMaterial
var _paving: ShaderMaterial
var _soil := MeshInstance3D.new()
var _device_footprints := PackedVector4Array()
var _grass: MultiMesh
var _blades: MultiMeshInstance3D
var _paint: ShaderMaterial
var _near: ArrayMesh
var _far: ArrayMesh
var _center := Vector2.INF
var _right := Vector2.ZERO
var _half_extents := Vector2.ZERO
var _grass_viewport := Vector2.INF
var _grass_pose := Transform3D.IDENTITY
var _grass_camera_transform := Transform3D.IDENTITY
var _grass_projection := Projection()
var _grass_lens_known := false
var _grass_height := -INF
var _grass_focus := Vector3.INF
var _wind := 0.
var _painted_wind := 0.


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_studio.shader = preload("res://sandbox/field/studio_floor.gdshader")
	var plane := PlaneMesh.new()
	plane.size = Navigation.FLOOR_LIMIT * 2.
	_soil.mesh = plane
	_soil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_soil)
	_apply_ground_style()


func set_ground_style(style: String) -> void:
	var next := style if style in STYLES else "panels"
	if next == ground_style: return
	ground_style = next
	if is_node_ready(): _apply_ground_style()


# Draft on the same opaque plane. The saved ground can still change
# while the catalog is open, and will be shown when Builder exits.
func set_builder_view(value: bool) -> void:
	if _builder_view == value: return
	_builder_view = value
	if is_node_ready(): _apply_ground_style()


func _apply_ground_style() -> void:
	var material := _studio
	var meadow := not _builder_view and ground_style == "grass"
	if _builder_view:
		if not _plan: _start_plan()
		material = _plan
	elif meadow:
		if not _blades: _start_grass()
		material = _paint
	elif ground_style in ["plaza", "dusk"]:
		if not _paving: _start_paving()
		material = _paving
	else:
		_studio.set_shader_parameter("grid_mode", ground_style == "grid")
	if _blades:
		_blades.visible = meadow
		# Keep the covered plots for an unchanged view when Builder closes.
		if ground_style != "grass" and _grass.visible_instance_count != 0:
			_grass.visible_instance_count = 0
			_center = Vector2.INF
			_grass_viewport = Vector2.INF
	# The meadow shader identifies the soil by its slight recess beneath the roots.
	_soil.position.y = -.004 if meadow else 0.
	material.set_shader_parameter("ground_half_size", Navigation.FLOOR_LIMIT)
	_soil.material_override = material
	_apply_device_footprints(material)
	ground_changed.emit()


func _start_plan() -> void:
	_plan = ShaderMaterial.new()
	_plan.shader = preload("res://sandbox/field/builder_floor.gdshader")
	Config.watch(self, ["builder.grid"], _configure_plan)
	_configure_plan()


func _configure_plan() -> void:
	var snap := Config.number("builder.grid", "normal_spacing", .25, .01, 2.)
	var guide := Config.number("builder.grid", "minimum_guide_spacing", .25, .05, 2.)
	_plan.set_shader_parameter("spacing", maxf(snap, guide))


func _start_paving() -> void:
	_paving = ShaderMaterial.new()
	_paving.shader = preload("res://sandbox/field/paving.gdshader")
	# Generated once and mipmapped so the finish stays still during zoom.
	var noise := FastNoiseLite.new()
	noise.seed = 931
	noise.frequency = .435
	noise.fractal_octaves = 2
	var grain := noise.get_seamless_image(128, 128)
	grain.generate_mipmaps()
	_paving.set_shader_parameter("grain", ImageTexture.create_from_image(grain))


func _start_grass() -> void:
	_grass = MultiMesh.new()
	_paint = ShaderMaterial.new()
	var noise := FastNoiseLite.new()
	noise.seed = 5286
	noise.frequency = .035
	noise.fractal_octaves = 3
	var gusts := ImageTexture.create_from_image(noise.get_seamless_image(256, 256))
	_paint.shader = preload("res://sandbox/field/meadow.gdshader")
	_paint.set_shader_parameter("gusts", gusts)
	_paint.set_shader_parameter("detail_radius", DETAIL_RADIUS)
	_paint.set_shader_parameter("wind_time", _wind)
	_grass.transform_format = MultiMesh.TRANSFORM_3D
	_near = _plot(BLADES_PER_TUFT)
	_far = _plot(DISTANT_BLADES)
	_grass.mesh = _near
	_blades = MultiMeshInstance3D.new()
	_blades.multimesh = _grass
	_blades.material_override = _paint
	_blades.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_blades)


func set_device_footprints(footprints: PackedVector4Array) -> void:
	_device_footprints = footprints.slice(0, DEVICE_LIMIT)
	if is_node_ready(): _apply_device_footprints(ground_material)


func _apply_device_footprints(material: ShaderMaterial) -> void:
	var shapes := _device_footprints.duplicate()
	shapes.resize(DEVICE_LIMIT)
	material.set_shader_parameter("device_footprints", shapes)
	material.set_shader_parameter("device_count", _device_footprints.size())


func update_field(delta: float, camera: Camera3D,
		view_height: float, focus: Vector3, reduced_motion: bool) -> void:
	if _builder_view or ground_style != "grass": return
	var viewport := camera.get_viewport().get_visible_rect().size
	_update_grass_geometry(camera, viewport, view_height, focus)
	# Keep elapsed wind when the blades disappear at overview scale.
	if not reduced_motion:
		_wind += delta
	if _wind != _painted_wind and _grass.visible_instance_count > 0:
		_painted_wind = _wind
		_paint.set_shader_parameter("wind_time", _wind)


func _update_grass_geometry(camera: Camera3D, viewport: Vector2, view_height: float,
		focus: Vector3) -> void:
	var pose := camera.global_transform
	var height_changed := view_height != _grass_height
	var same_view := viewport == _grass_viewport and pose == _grass_pose \
			and not height_changed and focus == _grass_focus
	if same_view:
		# A stationary camera can still change its lens. Check it once the
		# view holds still, since a moving camera already needs new coverage.
		var camera_transform := camera.get_camera_transform()
		var projection := camera.get_camera_projection()
		if _grass_lens_known and camera_transform == _grass_camera_transform and projection == _grass_projection:
			return
		_grass_camera_transform = camera_transform
		_grass_projection = projection
	_grass_lens_known = same_view

	# The finer ribbons shrink away before the mesh stops submitting them.
	# The remaining grass blends into the soil at landscape scale and
	# fades beneath the roots to keep the underside of the scene visible.
	if height_changed:
		var thinning := smoothstep(7.6, 10.5, view_height)
		var mesh := _far if thinning >= 1. else _near
		if _grass.mesh != mesh:
			_grass.mesh = mesh
		_paint.set_shader_parameter("thinning", thinning)
	var detail := (1. - smoothstep(24., 64., view_height)) * smoothstep(-.7, .1, pose.origin.y)
	if height_changed or pose.origin.y != _grass_pose.origin.y:
		_paint.set_shader_parameter("detail", detail)
	if focus != _grass_focus:
		_paint.set_shader_parameter("detail_focus", Vector2(focus.x, focus.z))
	_grass_viewport = viewport
	_grass_pose = pose
	_grass_height = view_height
	_grass_focus = focus
	var right := Vector2(pose.basis.x.x, pose.basis.x.z)
	var footprint := _footprint(camera, focus, right) if detail > 0. else Rect2()
	if footprint.has_area():
		var middle := footprint.get_center()
		var center := Vector2(focus.x, focus.z) + right * middle.x + right.orthogonal() * middle.y
		_cover(center, right, footprint.size * .5)
	elif _grass.visible_instance_count != 0:
		_grass.visible_instance_count = 0
		_center = Vector2.INF


func _footprint(camera: Camera3D, focus: Vector3, right: Vector2) -> Rect2:
	# Clip the detailed field to the finite frustum. This also works when
	# the horizon crosses the screen and some corner rays miss the ground.
	var points := PackedVector2Array([
		Vector2(-DETAIL_RADIUS, -DETAIL_RADIUS), Vector2(DETAIL_RADIUS, -DETAIL_RADIUS),
		Vector2(DETAIL_RADIUS, DETAIL_RADIUS), Vector2(-DETAIL_RADIUS, DETAIL_RADIUS),
	])
	var inside := camera.global_position - camera.global_basis.z * (camera.near + camera.far) * .5
	var front := right.orthogonal()
	for plane: Plane in camera.get_frustum():
		if plane.is_point_over(inside): plane = -plane
		var horizontal := Vector2(plane.normal.x, plane.normal.z)
		var slope := Vector2(horizontal.dot(right), horizontal.dot(front))
		var distance := plane.distance_to(focus) + minf(0., plane.normal.y * GRASS_HEIGHT) - FOOTPRINT_PADDING
		var clipped := PackedVector2Array()
		var from := points[-1]
		var from_distance := slope.dot(from) + distance
		for to in points:
			var to_distance := slope.dot(to) + distance
			if (from_distance > 0.) != (to_distance > 0.):
				clipped.append(from.lerp(to, from_distance / (from_distance - to_distance)))
			if to_distance <= 0.: clipped.append(to)
			from = to
			from_distance = to_distance
		if clipped.is_empty(): return Rect2()
		points = clipped
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	return bounds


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
	var pad := PLOT * .5 * (absf(right.x) + absf(right.y))
	var bounds := half_extents + Vector2(pad, pad)
	var radius := bounds.length()
	# Keep partially covered plots. Their individual roots fade at the rim.
	var limit := Navigation.FLOOR_LIMIT + Vector2.ONE * (PLOT * .5 + .25)
	var first := ((center - Vector2(radius, radius)).max(-limit) / PLOT).ceil()
	var last := ((center + Vector2(radius, radius)).min(limit) / PLOT).floor()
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
