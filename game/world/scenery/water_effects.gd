extends Node
## Optional effects on the bay's single opaque Tide mesh. The reflection
## camera shares the live world but never draws the water it feeds.

const WATER_LAYER := 1 << 19
const OVERSCAN := 1.08
const SIZES := [192, 256, 320, 384, 512, 640, 768, 1024]
const RESIZE_DELAY := .15
const SNAP_DISTANCE := 6.
const SNAP_DIRECTION_DOT := cos(deg_to_rad(25.))
# Measured from the authored Meadow and Tide triangles, relative to Bay.FLAT.
# The meadow stays level for another metre. Even after the maximum .4 m
# horizontal swell, the sea starts more than 2.75 m beyond the build area.
const MEADOW_MARGIN := Vector2(1.,1.)
const TIDE_MARGIN := Vector2(2.75,2.75)
const DRY_DELAY := .25

var material: ShaderMaterial
var _tide: MeshInstance3D
var _beach: ShaderMaterial
var _level: float
var _inland: Vector2
var _stock: Shader
var _effects: Shader
var _settings := {}
var _waves := 0.
var _caustics := -1.
var _reflections := 0.
var _still := false
var _mirror: SubViewport
var _camera: Camera3D
var _excluded: Dictionary[VisualInstance3D, int] = {}
var _compact := RenderingServer.get_video_adapter_type() != RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
var _max_side := 0
var _resize_wait := 0.
var _moving_interval := 0.
var _idle_interval := 0.
var _wait := 0.
var _last_view := Transform3D()
var _pose := Transform3D()
var _projection := Projection()
var _mirror_projection := Projection()
var _shift := 0.
var _dry_time := 0.


func setup(tide: MeshInstance3D, level: float, inland: Vector2) -> void:
	_tide = tide
	_level = level
	_inland = inland
	material = tide.material_override
	var meadow := tide.get_parent().get_node_or_null("Meadow") as MeshInstance3D
	if meadow: _beach = meadow.material_override as ShaderMaterial
	_stock = material.shader
	tide.visibility_changed.connect(_refresh)
	_refresh()


func apply(overrides: Dictionary, reduced_motion: bool) -> void:
	_settings = overrides
	var had_waves := _waves > 0.
	_waves = clampf(overrides.get("gerstner_waves",0),0.,100.) * .01
	_caustics = clampf(overrides.caustics,0.,100.) * .01 if overrides.has("caustics") else -1.
	_reflections = clampf(overrides.get("planar_reflections",0),0.,100.) * .01
	# Discrete GPUs follow the camera every frame by default. Shared-memory
	# devices default to 30 Hz. A still camera only needs slow boat motion.
	var refresh := _amount("reflection_refresh")
	var full_rate := refresh >= (1. if _compact else .5)
	_moving_interval = 0. if full_rate else 1. / lerpf(10.,50. if _compact else 110.,refresh)
	_idle_interval = 1. / lerpf(5.,25.,refresh)
	# A captured image for flat water might not cover animated wave lookups.
	if had_waves != (_waves > 0.) or _still != reduced_motion:
		_wait = _idle_interval
	var resolution := clampf(overrides.get("reflection_resolution",50),0.,100.)
	var base := 2 if _compact else 4
	var tier := remap(resolution,0.,50.,0.,base) if resolution <= 50. else \
		remap(resolution,50.,100.,base,SIZES.size()-1)
	var side: int = SIZES[roundi(tier)]
	if side != _max_side:
		_max_side = side
		_resize_wait = RESIZE_DELAY if _mirror else 0.
	_still = reduced_motion
	if _tide:
		_refresh()


func _refresh() -> void:
	var showing := _tide.is_visible_in_tree()
	set_process(showing and _reflections > 0.)
	if not is_processing():
		_release_mirror()
	if not showing or (_waves == 0. and _caustics < 0. and _reflections == 0.):
		if material.shader != _stock:
			for key in ["gerstner_waves","caustics","planar_reflections","swell_speed","wave_length","caustic_scale","caustic_speed"]:
				material.set_shader_parameter(key,null)
			material.shader = _stock
	else:
		# Compile once. Changing sliders only updates uniforms on the shared mesh.
		if not _effects:
			_effects = Shader.new()
			_effects.code = "#define WATER_EFFECTS\n" + _stock.code
		if material.shader != _effects:
			material.shader = _effects
		material.set_shader_parameter("gerstner_waves",_waves)
		material.set_shader_parameter("caustics",_caustics)
		material.set_shader_parameter("swell_speed",_amount("wave_speed"))
		for key in ["wave_length","caustic_scale","caustic_speed"]:
			material.set_shader_parameter(key,_amount(key))
		material.set_shader_parameter("planar_reflections",_reflections if _mirror else 0.)
	for surface: ShaderMaterial in [material,_beach]:
		if surface:
			surface.set_shader_parameter("shoreline",_amount("shoreline"))
			surface.set_shader_parameter("shore_width",_amount("shore_width"))
			surface.set_shader_parameter("still_water_effects",_still)
	material.set_shader_parameter("shore_foam",_amount("shore_foam"))


func _amount(key: String) -> float:
	return clampf(_settings.get(key,50),0.,100.) * .01


func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED or what == NOTIFICATION_EXIT_TREE:
		_release_mirror()


func _release_mirror() -> void:
	if not _mirror:
		return
	_mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED
	material.set_shader_parameter("planar_reflections",0.)
	material.set_shader_parameter("mirror_map",null)
	material.set_shader_parameter("mirror_projection",null)
	material.set_shader_parameter("mirror_shift",null)
	_shift = 0.
	_dry_time = 0.
	for item: VisualInstance3D in _excluded:
		if is_instance_valid(item): item.layers = _excluded[item]
	_excluded.clear()
	_mirror.queue_free()
	_mirror = null
	_camera = null


func _create_mirror() -> void:
	# Skip the tide itself and the 34,040 grass blades. Tiny shore details
	# already have their own batches and don't resolve in the reflection.
	_exclude(_tide)
	var land := _tide.get_parent()
	var grass := land.get_node_or_null("Grass") as MultiMeshInstance3D
	if grass: _exclude(grass)
	var coast := land.get_node_or_null("Archipelago")
	if coast:
		for child in coast.get_children():
			if child is MultiMeshInstance3D: _exclude(child)
	_mirror = SubViewport.new()
	_mirror.name = "WaterReflection"
	_mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_mirror.gui_disable_input = true
	_mirror.canvas_cull_mask = 0
	_mirror.positional_shadow_atlas_size = 0
	_mirror.mesh_lod_threshold = 8. if _compact else 5.
	add_child(_mirror)
	_camera = Camera3D.new()
	# The mirror follows the rendered view. Interpolating its captured pose
	# again would put the image behind the projection used by the sea.
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.environment = Environment.new()
	_mirror.add_child(_camera)
	material.set_shader_parameter("mirror_map",_mirror.get_texture())
	material.set_shader_parameter("planar_reflections",_reflections)


func _exclude(item: VisualInstance3D) -> void:
	_excluded[item] = item.layers
	item.layers = WATER_LAYER


func _sees_water(source: Camera3D, size: Vector2) -> bool:
	if source.global_position.y <= _level or (source.cull_mask & WATER_LAYER) == 0:
		return false
	# Limit the corner test to the stage's perspective lens. Parallel rays
	# can straddle the sea without any corner segment touching it.
	if source.projection != Camera3D.PROJECTION_PERSPECTIVE:
		return true
	# From above, test the opaque meadow first. A ray can pass through it
	# long before reaching sea level, especially at a shallow angle.
	var above := source.get_camera_transform().origin.y > 2. * source.near
	var plane := Plane(Vector3.UP,0. if above else _level)
	var half := _inland + MEADOW_MARGIN if above else _inland
	var hits := 0
	for corner: Vector2 in [Vector2.ZERO,Vector2(size.x,0.),size,Vector2(0.,size.y)]:
		var point = plane.intersects_segment(source.project_ray_origin(corner),source.project_position(corner,source.far))
		if point == null: continue
		hits += 1
		if absf(point.x) > half.x or absf(point.z) > half.y:
			return true
	# A horizon between corners also crosses the sea. An entirely skyward
	# view never reaches the water.
	return hits > 0 and hits < 4


# Top rows of the upside-down view often contain the entire village. They
# cannot be sampled where both ends of the row hit the hole in the Tide
# mesh. Solve for the first row to leave that rectangle, in mirror UVs.
func _unused_rows(pose: Transform3D) -> float:
	var height := _level - pose.origin.y
	if height <= 0.: return 0.
	# plane_light displaces UVs by (.008,.024) times brush noise (+/-.5)
	# and three times the difference between two unit normals (at most 2).
	var pad := Vector2(.0521,.1561) if _waves > 0. else Vector2(.005,.013)
	if _still: pad = Vector2.ZERO
	var half := _inland + TIDE_MARGIN
	var eye := Vector2(pose.origin.x,pose.origin.z)
	var span := pose.basis.x * ((1. + 2. * pad.x) / _mirror_projection.x.x)
	var step := pose.basis.y * (2. / _mirror_projection.y.y)
	var top := -pose.basis.z + step * (.5 + pad.y)
	# At sea level, point = eye + height * ray.xz / ray.y. Multiply by
	# ray.y to make all four bounds linear in the vertical texture coordinate.
	var slope := eye * step.y + Vector2(step.x,step.z) * height
	var plus := (half * step.y + slope).maxf(.00001)
	var minus := (half * step.y - slope).maxf(.00001)
	var first := 1.
	for ray: Vector3 in [top - span,top + span]:
		if ray.y <= 0.: return 0.
		var center := eye * ray.y + Vector2(ray.x,ray.z) * height
		var limit := half * ray.y
		var end := ((limit + center) / plus).min((limit - center) / minus)
		first = minf(first,minf(end.x,end.y))
	# Leave two bilinear taps and shift by whole blocks of texels. Keep the
	# standard perspective at the shore where a small shift saves little.
	var rows := floori((first - 2. * pad.y) * _mirror.size.y - 2.) & ~15
	return float(rows) / _mirror.size.y if rows * 3 >= _mirror.size.y else 0.


func _frame_mirror(source: Camera3D, pose: Transform3D, lens_changed: bool) -> void:
	if lens_changed:
		_camera.keep_aspect = source.keep_aspect
		_camera.projection = source.projection
		_camera.size = source.size * OVERSCAN
		_camera.fov = rad_to_deg(2. * atan(tan(deg_to_rad(source.fov)*.5) * OVERSCAN))
		_camera.frustum_offset = source.frustum_offset * Vector2(1.,-1.)
		_camera.near = source.near
		_camera.far = source.far
		_mirror_projection = _camera.get_camera_projection()
	var shift := _unused_rows(pose) if source.projection == Camera3D.PROJECTION_PERSPECTIVE else 0.
	if shift == _shift and not lens_changed: return
	_shift = shift
	if shift > 0.:
		# Translate the frustum instead of resizing the viewport. This culls
		# unsampled geometry while keeping resolution, cadence and pixel grid.
		var extent := source.near * 2. / _mirror_projection.y.y
		_camera.keep_aspect = Camera3D.KEEP_HEIGHT
		_camera.set_frustum(extent,Vector2(0.,-extent * shift),source.near,source.far)
	elif not lens_changed:
		_camera.keep_aspect = source.keep_aspect
		_camera.projection = source.projection
	material.set_shader_parameter("mirror_shift",shift)


func _process(delta: float) -> void:
	var view := get_viewport()
	if view.disable_3d:
		_release_mirror()
		return
	_resize_wait -= delta
	_wait += delta
	# Idle pacing can skip a main draw while subviewports keep rendering.
	if RenderingServer.viewport_get_update_mode(view.get_viewport_rid()) == RenderingServer.VIEWPORT_UPDATE_DISABLED:
		return
	var source := view.get_camera_3d()
	var size := view.get_visible_rect().size
	if not source or size.x < 2. or size.y < 2.:
		_release_mirror()
		return
	var pose := source.get_camera_transform()
	var projection := source.get_camera_projection()
	var lens_changed := projection != _projection or not _mirror
	var moved := lens_changed or not pose.is_equal_approx(_pose)
	var interval := _moving_interval if moved else _idle_interval
	var previous := _last_view
	_last_view = pose
	if _mirror and _wait < interval and not lens_changed and _dry_time == 0.:
		# A teleport or sharp cut can leave the new shore outside the old
		# image. Compare consecutive views so a steady orbit stays capped.
		if not moved or (pose.origin.distance_squared_to(previous.origin) < SNAP_DISTANCE * SNAP_DISTANCE
				and pose.basis.z.dot(previous.basis.z) > SNAP_DIRECTION_DOT):
			return
		_wait = 0.
	if not _sees_water(source,size):
		# UPDATE_ONCE is already dormant. Keep the target briefly during
		# horizon crossings instead of recreating it and retagging layers.
		if _mirror:
			_dry_time += delta
			if _dry_time >= DRY_DELAY: _release_mirror()
		return
	_dry_time = 0.
	if not _mirror:
		_create_mirror()
		_resize_wait = 0.
	# Carry fractional time through capped refreshes to avoid losing an
	# entire frame whenever the requested cadence falls between two ticks.
	_pose = pose
	_projection = projection
	_wait = fmod(_wait, interval) if interval > 0. else 0.
	# Defer slider edits only while the target still fits the source lens.
	if lens_changed or _resize_wait <= 0.:
		var target := Vector2i((size * minf(1.,_max_side / maxf(size.x,size.y))).round()).maxi(2)
		if target != _mirror.size:
			_mirror.size = target
			lens_changed = true
	_camera.cull_mask = source.cull_mask & ~WATER_LAYER
	# Share the sky and ambient changes without a second set of post effects.
	var env := source.get_world_3d().environment
	if env:
		_camera.environment.background_mode = env.background_mode
		_camera.environment.sky = env.sky
		_camera.environment.ambient_light_source = env.ambient_light_source
		_camera.environment.ambient_light_color = env.ambient_light_color
		_camera.environment.ambient_light_energy = env.ambient_light_energy
	pose.origin.y = 2. * _level - pose.origin.y
	pose.basis = pose.basis.scaled(Vector3(1.,-1.,1.))
	pose.basis.y = -pose.basis.y # Keep a right-handed camera.
	_camera.global_transform = pose
	_frame_mirror(source,pose,lens_changed)
	# Project in world space with the last captured pose between updates.
	material.set_shader_parameter("mirror_projection",_mirror_projection * Projection(pose.affine_inverse()))
	_mirror.render_target_update_mode = SubViewport.UPDATE_ONCE
