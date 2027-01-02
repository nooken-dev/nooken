extends DirectionalLight3D
## Studio light and a shallow focus plane tied to navigation, in metres.
## The camera processes only 3D. Desktop surfaces and the HUD render later.

const Config := preload("res://config/game_config.gd")
const Field := preload("res://sandbox/field/meadow.gd")
const Navigation := preload("res://sandbox/navigation.gd")
const U := preload("res://ui/paint.gd")
const FULL_HD_PIXELS := 1920 * 1080

var _camera: Camera3D
var _navigation: Navigation
var _field: Field
var _devices: Node3D
var _band_stage: Node3D
var _sky := Environment.new()
var _gradient := ProceduralSkyMaterial.new()
var _lens := CameraAttributesPractical.new()
var _material: ShaderMaterial
var _focus := Vector4.ZERO
var _sharp := Vector2.ZERO
var _effects := true
var _adjustments := Vector3(.35, .65, 1.)
var _blur := false
var _shadows := false
# NVK can wash out a composited Wayland window when the lens pass runs.
var _fullscreen_only := DisplayServer.get_name() == "Wayland" and "(NVK " in RenderingServer.get_video_adapter_name()
var _resize_until := 0
var _aa_resize_pending := false
var _use_screen_space_aa := false
var _initial_msaa: Viewport.MSAA
var _initial_screen_space_aa: Viewport.ScreenSpaceAA


func _init(camera: Camera3D, navigation: Navigation, field: Field) -> void:
    _camera = camera
    _navigation = navigation
    _field = field


func _ready() -> void:
    # Apply after orbit, placement and the live texture updates.
    process_priority = 1
    _devices = get_parent().devices
    _band_stage = get_parent().band_stage
    directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    shadow_blur = 1.65
    shadow_normal_bias = .68
    _sky.background_mode = Environment.BG_SKY
    _sky.sky = Sky.new()
    _sky.sky.radiance_size = Sky.RADIANCE_SIZE_32
    _sky.sky.sky_material = _gradient
    _sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    _sky.fog_mode = Environment.FOG_MODE_DEPTH
    _sky.fog_depth_curve = 1.35
    _sky.fog_sky_affect = 0.
    _camera.environment = _sky
    if RenderingServer.get_current_rendering_method() == "forward_plus":
        _camera.attributes = _lens
        _initial_msaa = get_viewport().msaa_3d
        _initial_screen_space_aa = get_viewport().screen_space_aa
        get_viewport().size_changed.connect(_resize)
        Config.watch(self, ["preferences.display"], _configure)
    _field.ground_changed.connect(_configure)
    U.watch_palette(self, _configure)
    _configure()


# Camera effects leave the surface finish, light and contact shadows intact.
func set_effects(enabled: bool) -> void:
    if enabled == _effects: return
    _effects = enabled
    if is_node_ready(): _update_effects()


func set_adjustments(blur: float, focus: float, fog: float) -> void:
    var values := Vector3(blur, focus, fog)
    if values == _adjustments: return
    _adjustments = values
    if is_node_ready(): _update_effects()


func _configure() -> void:
    var dark := _field.ground_style == "dusk" or (_field.ground_style != "plaza" and U.Palette.dark)
    _sky.fog_light_color = Color("d9a187") if dark else Color("faf3ed")
    _gradient.sky_horizon_color = _sky.fog_light_color
    _gradient.ground_horizon_color = _sky.fog_light_color
    _gradient.sky_top_color = Color("453a55") if dark else Color("c6d4ec")
    # The far clip can expose a sliver below the skyline at shallow pitches.
    _gradient.ground_bottom_color = Color("775865") if dark else Color("d6cdd4")
    _gradient.ground_curve = .42
    _gradient.sky_curve = .28
    _gradient.sun_angle_max = 9.
    _sky.ambient_light_color = Color("b2accd") if dark else Color("e7ebff")
    _sky.ambient_light_energy = .39 if dark else .72
    light_color = Color("ffb87c") if dark else Color("ffefda")
    light_energy = 1.42 if dark else 1.12
    look_at_from_position(Vector3(4., 3. if dark else 7., -6.), Vector3.ZERO)
    var quality := Config.integer("preferences.display", "quality", -1)
    var discrete := RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
    _shadows = _camera.attributes != null and (quality == 3 or (discrete and quality in [-1, 2]))
    _use_screen_space_aa = OS.get_name() == "Linux" and discrete and quality in [-1, 2]
    if _camera.attributes:
        _update_antialiasing()
    _sky.fog_aerial_perspective = .42 if _shadows else 0.
    _sky.fog_sun_scatter = .075 if dark else .025
    _material = _field.ground_material
    _material.set_shader_parameter("dusk", dark)
    _material.set_shader_parameter("focus_frame", _focus)
    _update_effects()


func _update_effects() -> void:
    var blur := _adjustments.x if _effects and Config.flag("preferences.display", "focus", true) else 0.
    _blur = _shadows and blur > 0.
    _sky.fog_enabled = _effects and _adjustments.z > 0.
    _sky.fog_density = _adjustments.z
    _material.set_shader_parameter("soft_focus", blur)
    _material.set_shader_parameter("focus_band", _focus_band())
    _update_blur_amount(_navigation.view_height)
    _sync_camera()


func _focus_band() -> float:
    return lerpf(.56, 1.74, _adjustments.y)


func _update_blur_amount(height: float) -> void:
    _lens.dof_blur_amount = .067 * _adjustments.x * smoothstep(3., 6., height)


func _resize() -> void:
    # Reuse the field's own distance filtering during continuous resize.
    _resize_until = Time.get_ticks_msec() + 150
    _aa_resize_pending = true


func _update_antialiasing() -> void:
    var viewport := get_viewport()
    var size := get_window().size
    var use_smaa := _use_screen_space_aa and size.x * size.y >= FULL_HD_PIXELS
    var msaa := Viewport.MSAA_DISABLED if use_smaa else _initial_msaa
    var screen_space := Viewport.SCREEN_SPACE_AA_SMAA if use_smaa else _initial_screen_space_aa
    if viewport.msaa_3d != msaa: viewport.msaa_3d = msaa
    if viewport.screen_space_aa != screen_space: viewport.screen_space_aa = screen_space


func _process(_delta: float) -> void:
    # A resize may cross the quality threshold repeatedly while dragging.
    if _aa_resize_pending and Time.get_ticks_msec() >= _resize_until:
        _aa_resize_pending = false
        _update_antialiasing()
    _sync_camera()


func _sync_camera() -> void:
    var pivot := _navigation.focus_point
    var height := _navigation.view_height
    var distance := _camera.position.distance_to(pivot)
    var perspective := _camera.projection == Camera3D.PROJECTION_PERSPECTIVE
    var frame := Vector4(pivot.x, pivot.z, height, distance)
    if _focus != frame:
        _material.set_shader_parameter("focus_frame", frame)
    # A shallow perspective sees further across the floor. Let the haze
    # recede with the horizon, reaching full opacity before the far clip.
    var reach := 1.12
    if perspective:
        reach = lerpf(3.75, 1.8, smoothstep(.08, .59, absf(_camera.basis.z.y)))
    var horizon := minf(_camera.far - height * .04, distance + height * reach)
    if not is_equal_approx(_sky.fog_depth_end, horizon): _sky.fog_depth_end = horizon
    if not is_equal_approx(_focus.z, height) or not is_equal_approx(_focus.w, distance):
        _sky.fog_depth_begin = distance + height * .14
        directional_shadow_max_distance = distance + height * .9
        _lens.dof_blur_far_transition = height * (.66 if perspective else .39)
        _lens.dof_blur_near_transition = height * (.21 if perspective else .25)
        _update_blur_amount(height)
    _focus = frame
    if not _camera.attributes: return
    var settled := Time.get_ticks_msec() >= _resize_until
    var cast := _shadows and settled and _devices.get_child_count() > 0
    if cast != shadow_enabled: shadow_enabled = cast
    var enable := _blur and settled and height > 3. and (not _fullscreen_only or
        get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN])
    if _lens.dof_blur_far_enabled != enable:
        _lens.dof_blur_far_enabled = enable
        _lens.dof_blur_near_enabled = enable
    if not enable: return
    var band := height * _focus_band()
    var sharp := Vector2(distance - band * (.39 if perspective else .51),
        distance + band * (.48 if perspective else .33))
    if _devices.get_child_count() > 0:
        sharp = _protect_screens(sharp, perspective, height, distance)
    if _sharp.is_equal_approx(sharp): return
    _sharp = sharp
    _lens.dof_blur_near_distance = maxf(.01, sharp.x)
    _lens.dof_blur_far_distance = sharp.y


# Include the full depth of each visible, angled browser quad, even if
# the panel has just moved or rotated across an edge of the focus band.
func _protect_screens(sharp: Vector2, perspective: bool, height: float, distance: float) -> Vector2:
    var view := _camera.global_transform.affine_inverse()
    var pixels := get_viewport().get_visible_rect().size
    var half := pixels * (height * .5 / maxf(1., pixels.y))
    for device: Node in _devices.get_children():
        var feed := device.get_node_or_null(^"Screen/LiveBrowser") as MeshInstance3D
        sharp = _include_screen(sharp, feed, view, half, perspective, distance)
    return _include_screen(sharp, _band_stage.call("video_plane"), view, half, perspective, distance)


func _include_screen(sharp: Vector2, feed: MeshInstance3D, view: Transform3D,
        half: Vector2, perspective: bool, distance: float) -> Vector2:
    if not feed or not feed.is_visible_in_tree(): return sharp
    var box := view * feed.global_transform * feed.get_aabb()
    if box.position.z >= -_camera.near or box.end.z <= -_camera.far: return sharp
    var limit := half * (-box.position.z / distance if perspective else 1.)
    if box.end.x < -limit.x or box.position.x > limit.x or box.end.y < -limit.y or box.position.y > limit.y:
        return sharp
    return Vector2(minf(sharp.x, -box.end.z - .09), maxf(sharp.y, -box.position.z + .09))
