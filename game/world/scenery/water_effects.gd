extends Node
## Optional effects on the bay's single opaque Tide mesh. The reflection
## camera shares the live world but never draws the water it feeds.

const WATER_LAYER := 1 << 19
const MAX_SIDE := 512.
const INTERVAL := 1. / 20.
const OVERSCAN := 1.18

var material: ShaderMaterial
var _tide: MeshInstance3D
var _level: float
var _inland: Vector2
var _stock: Shader
var _effects: Shader
var _waves := 0.
var _caustics := -1.
var _reflections := 0.
var _still := false
var _mirror: SubViewport
var _camera: Camera3D
var _layers: int
var _wait := 0.


func setup(tide: MeshInstance3D, level: float, inland: Vector2) -> void:
	_tide = tide
	_level = level
	_inland = inland
	material = tide.material_override
	_stock = material.shader
	tide.visibility_changed.connect(_refresh)
	_refresh()


func apply(overrides: Dictionary, reduced_motion: bool) -> void:
	_waves = clampf(overrides.get("gerstner_waves",0),0.,100.) * .01
	_caustics = clampf(overrides.caustics,0.,100.) * .01 if overrides.has("caustics") else -1.
	_reflections = clampf(overrides.get("planar_reflections",0),0.,100.) * .01
	_still = reduced_motion
	if _tide:
		_refresh()


func _refresh() -> void:
	var showing := _tide.is_visible_in_tree()
	set_process(showing and _reflections > 0.)
	if not is_processing():
		_release_mirror()
	elif not _mirror:
		_wait = 0.
	if not showing or (_waves == 0. and _caustics < 0. and _reflections == 0.):
		if material.shader != _stock:
			for key in ["gerstner_waves","caustics","planar_reflections","still_water_effects"]:
				material.set_shader_parameter(key,null)
			material.shader = _stock
		return
	# Compile on first use. The stock shader has no extra varyings, samples
	# or branches. Both variants retain the region, weather and tide uniforms.
	if not _effects:
		_effects = Shader.new()
		_effects.code = "#define WATER_EFFECTS\n" + _stock.code
	if material.shader != _effects:
		material.shader = _effects
	material.set_shader_parameter("gerstner_waves",_waves)
	material.set_shader_parameter("caustics",_caustics)
	material.set_shader_parameter("still_water_effects",_still)
	material.set_shader_parameter("planar_reflections",_reflections if _mirror else 0.)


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
	_tide.layers = _layers
	_mirror.queue_free()
	_mirror = null
	_camera = null


func _create_mirror() -> void:
	_layers = _tide.layers
	_tide.layers = WATER_LAYER
	_mirror = SubViewport.new()
	_mirror.name = "WaterReflection"
	_mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_mirror.gui_disable_input = true
	_mirror.canvas_cull_mask = 0
	_mirror.positional_shadow_atlas_size = 0
	_mirror.mesh_lod_threshold = 4.
	add_child(_mirror)
	_camera = Camera3D.new()
	_camera.environment = Environment.new()
	_mirror.add_child(_camera)
	material.set_shader_parameter("mirror_map",_mirror.get_texture())
	material.set_shader_parameter("planar_reflections",_reflections)


func _sees_water(source: Camera3D, size: Vector2) -> bool:
	if source.global_position.y <= _level or (source.cull_mask & WATER_LAYER) == 0:
		return false
	# If the entire frustum meets the tide plane inside the flat meadow,
	# the mesh's huge bounding box is a false positive.
	var plane := Plane(Vector3.UP,_level)
	for corner: Vector2 in [Vector2.ZERO,Vector2(size.x,0.),size,Vector2(0.,size.y)]:
		var point = plane.intersects_ray(source.project_ray_origin(corner),source.project_ray_normal(corner))
		if point == null or absf(point.x) > _inland.x or absf(point.z) > _inland.y:
			return true
	return false


func _process(delta: float) -> void:
	var view := get_viewport()
	if view.disable_3d:
		_release_mirror()
		return
	_wait -= delta
	if _wait > 0.:
		return
	_wait = INTERVAL
	var source := view.get_camera_3d()
	var size := view.get_visible_rect().size
	if not source or size.x < 2. or size.y < 2. or not _sees_water(source,size):
		_release_mirror()
		return
	if not _mirror:
		_create_mirror()
	_mirror.size = Vector2i((size * minf(1.,MAX_SIDE / maxf(size.x,size.y))).round()).maxi(2)
	_camera.cull_mask = source.cull_mask & ~WATER_LAYER
	_camera.keep_aspect = source.keep_aspect
	_camera.projection = source.projection
	# Allow for wave distortion and for camera movement between captures.
	_camera.size = source.size * OVERSCAN
	_camera.fov = rad_to_deg(2. * atan(tan(deg_to_rad(source.fov)*.5) * OVERSCAN))
	_camera.frustum_offset = source.frustum_offset * Vector2(1.,-1.)
	_camera.near = source.near
	_camera.far = source.far
	# Share the sky and ambient changes without a second set of post effects.
	var env := source.get_world_3d().environment
	if env:
		_camera.environment.background_mode = env.background_mode
		_camera.environment.sky = env.sky
		_camera.environment.ambient_light_source = env.ambient_light_source
		_camera.environment.ambient_light_color = env.ambient_light_color
		_camera.environment.ambient_light_energy = env.ambient_light_energy
	var pose := source.get_camera_transform()
	pose.origin.y = 2. * _level - pose.origin.y
	pose.basis = pose.basis.scaled(Vector3(1.,-1.,1.))
	pose.basis.y = -pose.basis.y # Keep a right-handed camera.
	_camera.global_transform = pose
	# Project in world space with the last captured pose between updates.
	material.set_shader_parameter("mirror_projection",_camera.get_camera_projection() * Projection(pose.affine_inverse()))
	_mirror.render_target_update_mode = SubViewport.UPDATE_ONCE
