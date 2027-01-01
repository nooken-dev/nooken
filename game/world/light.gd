extends Node3D

# Interior providers can adapt the freshly calculated light without
# compounding an earlier weather tint or replacing island lighting.
signal applied

# A glazed room can supply the far edge of its in-focus interior in camera
# space. A closed room (or a view filled by its floor) needs no lens pass.
var exterior_depth: Callable

const Config:=preload("res://config/game_config.gd")
const GraphicsEffects := preload("res://world/graphics_effects.gd")
var daylight:=DirectionalLight3D.new()
var bounce:=DirectionalLight3D.new()
var env:=Environment.new()
var atmosphere:=ShaderMaterial.new()
var lens:=CameraAttributesPractical.new()
var vignette:=ShaderMaterial.new()
var quality := -1
var cinematic_supported := RenderingServer.get_current_rendering_method() == "forward_plus"
var distance_blur_requires_fullscreen := (DisplayServer.get_name() == "Wayland" and
    "(NVK " in RenderingServer.get_video_adapter_name())
var cinematic := false
var edge := ColorRect.new()

var evening:=0.
var room:=false
var compatibility := RenderingServer.get_current_rendering_method()=="gl_compatibility"
var lamps:=Node3D.new()
var bloom_emission := 0.
var contact: MeshInstance3D
var _desktop := false
var _desktop_render_limit := 1.
var _ultra_detail := 1.
var _render_percent := 100
var _ultra_scale := 1.
var _ultra_msaa := Viewport.MSAA_8X
var _ultra_shadow_samples := 32
var _scaling_mode := Viewport.SCALING_3D_MODE_BILINEAR
var _effects := {}
var _shadow_filter := RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
var _applied_shadow_filter := -1
var _shadow_blur := 1.22
var _integrated_low := false
var _compact_samples := false
var _focus_override := -1
var _focus_scale := 1.
var _transition_scale := 1.
var _focus_transition := 8.
var _focus_amount := .049
var _cinematic_focus_amount := .20
enum Bokeh { DEFAULT, COMPACT, CIRCULAR }
var _bokeh := Bokeh.DEFAULT
var _last_focus_distance := -1.
var _last_focus_emphasis := 0.

# Only scenery opts into this include. Switching it once per preset updates
# shared materials, including already planted trees and furnished rooms.
static var _scenery_lighting: ShaderInclude = preload("res://assets/shaders/scenery_lighting.gdshaderinc")
static var _pixel_lighting := _scenery_lighting.code
const LIGHT_PIXELS := 1536*864
const DESKTOP_PIXELS := 1344*756
const BALANCED_PIXELS := 1792*1008
const HIGH_INTEGRATED_PIXELS := 1408*784
const HIGH_SCREEN_SPACE_AA_PIXELS := 1920*1080
const MAX_CINEMATIC_FOCUS := .24
const CINEMATIC_MEDIUM_PIXELS := 2560*1440

# Discrete adapters keep the original defaults. On a shared-memory Linux
# GPU the desktop compositor and the island compete for memory bandwidth.
static func compact_gpu() -> bool:
    return OS.get_name()=="Linux" and RenderingServer.get_video_adapter_type() in [
        RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, RenderingDevice.DEVICE_TYPE_CPU]


# A software renderer stays on its original, smaller target. The new
# shader and antialiasing path is for hardware running Forward+.
func integrated_scene() -> bool:
    return OS.get_name()=="Linux" and RenderingServer.get_current_rendering_method()=="forward_plus" and \
        RenderingServer.get_video_adapter_type()==RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU


func integrated_high(preset: int) -> bool:
    return preset == 2 and integrated_scene()


func _discrete_high() -> bool:
    return quality == 2 and OS.get_name() == "Linux" and cinematic_supported and (
        RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU)


func _preset_blur(preset: int) -> bool:
    return preset >= 2 and not integrated_high(preset)


func distance_blur_available(preset: int) -> bool:
    return _preset_blur(preset) and _blur_supported()


func _blur_supported() -> bool:
    # NVK can wash out the 3D image with depth of field on a composited Wayland window.
    return not compatibility and (not distance_blur_requires_fullscreen or
        get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN])


func effect_unavailable(id: String) -> String:
    match id:
        "hdr_lighting", "ambient_occlusion", "global_illumination", "volumetric_fog":
            if not cinematic_supported: return L10n.text("Requires Forward+.")
            # SSIL and SSAO share the layered depth path that fails on Dozen.
            if id == "global_illumination" and contact: return L10n.text("Unavailable on Mesa Dozen.")
        "depth_of_field":
            if compatibility: return L10n.text("Requires Forward+ or Mobile.")
            if not _blur_supported(): return L10n.text("Requires full screen on NVK.")
    return ""


# Midpoint is the selected preset's normal strength, including Cinematic and
# live world.lighting tuning. A manual choice can opt into a pass on Low.
func effect_defaults(distance_blur := true) -> Dictionary:
    var post := quality != 0 and not integrated_high(quality)
    var occlusion := quality != 0 if contact else post and cinematic_supported
    # Compatibility has three fixed shadow kernels and ignores shadow_blur.
    var shadows := 50
    if compatibility: shadows = 0 if quality == 0 else (100 if quality == 3 else 50)
    return {
        "hdr_lighting": 0,
        "soft_shadows": shadows,
        "ambient_occlusion": 50 if occlusion else 0,
        "tone_mapping": 0 if compatibility else 50,
        "color_grading": 50,
        "global_illumination": 0,
        "emissive_bloom": 50 if post else 0,
        "volumetric_fog": 0,
        # Keep inherited tuning while windowed. focus() gates the lens each frame.
        "depth_of_field": 50 if distance_blur and not compatibility and _preset_blur(quality) else 0,
    }


# Return whether the stage needs to replay its time, room and weather lighting.
# Keep an unavailable NVK focus choice for the next full-screen frame.
func set_effects(effects: Dictionary) -> bool:
    if effects.is_empty() and _effects.is_empty(): return false
    var next := {}
    for id: String in effect_defaults():
        if effects.has(id) and (id == "depth_of_field" or effect_unavailable(id).is_empty()):
            next[id] = clampi(int(effects[id]), 0, 100)
            if next[id] > 0:
                for control: Dictionary in GraphicsEffects.tuning(id):
                    if effects.has(control.id):
                        next[control.id] = clampi(int(effects[control.id]), 0, 100)
    if _effects == next: return false
    # apply() incorporates these two overrides into the base sun and exposure.
    # Location providers listening to applied can also copy the environment.
    var relight: bool = (applied.has_connections()
        or _effects.get("hdr_lighting", 0) != next.get("hdr_lighting", 0)
        or _effects.get("tone_exposure", 50) != next.get("tone_exposure", 50))
    _effects = next
    _apply_look()
    return relight


func _setup_contact(camera: Camera3D) -> void:
    # Dozen's layered SSAO produces a checkerboard or a uniform dark tint.
    # Keep the scene's normal forward lighting, tonemapping and soft shadows.
    contact = MeshInstance3D.new()
    contact.name = "ContactShade"
    var quad := QuadMesh.new()
    quad.size = Vector2(2., 2.)
    var shade := ShaderMaterial.new()
    shade.shader = load("res://assets/shaders/contact.gdshader")
    shade.render_priority = -100
    quad.material = shade
    contact.mesh = quad
    contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    contact.position.z = -1.
    contact.extra_cull_margin = 2.
    camera.add_child(contact)

func setup(camera: Camera3D) -> void:
    _scaling_mode = get_viewport().scaling_3d_mode
    var world:=WorldEnvironment.new()
    add_child(world)
    world.environment=env
    env.background_mode=Environment.BG_SKY
    env.sky=Sky.new()
    env.sky.radiance_size=Sky.RADIANCE_SIZE_128
    atmosphere.shader=preload("res://assets/shaders/sky.gdshader")
    env.sky.sky_material=atmosphere
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
    if cinematic_supported and OS.get_environment("NOOKEN_DOZEN") == "1":
        _setup_contact(camera)
    env.ssao_radius=.70
    env.ssao_power=1.32
    env.ssao_light_affect=.34
    env.ssao_detail=.55
    env.glow_blend_mode=Environment.GLOW_BLEND_MODE_ADDITIVE
    env.volumetric_fog_length=48.
    env.volumetric_fog_sky_affect=.1
    env.volumetric_fog_gi_inject=0.
    env.fog_enabled=true
    env.fog_mode=Environment.FOG_MODE_DEPTH
    env.fog_sky_affect=.04
    env.fog_light_energy=.89
    add_child(daylight)
    daylight.name="Sun"
    daylight.shadow_enabled=true
    daylight.shadow_blur=1.22
    daylight.shadow_bias=.042
    daylight.shadow_normal_bias=1.18
    daylight.light_angular_distance=.53
    daylight.directional_shadow_blend_splits=true
    daylight.directional_shadow_split_1=.24
    daylight.directional_shadow_split_2=.426
    daylight.directional_shadow_split_3=.676
    add_child(bounce)
    bounce.name="Edge"
    bounce.rotation_degrees=Vector3(-31.,146.,0.)
    bounce.light_specular=.41
    add_child(lamps)
    for i in 2:
        var glow=OmniLight3D.new()
        glow.omni_range=9.
        glow.position=Vector3(-2.8+i*5.6,3.5,0.)
        glow.light_specular=.52
        lamps.add_child(glow)
    camera.attributes=lens
    var overlay=CanvasLayer.new()
    overlay.layer=1
    add_child(overlay)
    edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    edge.mouse_filter=Control.MOUSE_FILTER_IGNORE
    vignette.shader=preload("res://assets/shaders/lens.gdshader")
    edge.material=vignette
    overlay.add_child(edge)
    configure()
    _read_desktop_budget()
    Config.watch(self, ["desktop.background"], _read_desktop_budget)
    apply(0.,false)

func configure() -> void:
    var scale := Config.number("world.lighting","ultra_render_scale",1.,.5,1.)
    var msaa: Viewport.MSAA = {
        2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X,
    }.get(Config.integer("world.lighting","ultra_msaa",8), Viewport.MSAA_8X)
    var shadow_samples := Config.integer("world.lighting","ultra_shadow_samples",32)
    var render_budget_changed := scale != _ultra_scale or msaa != _ultra_msaa or shadow_samples != _ultra_shadow_samples
    _ultra_scale = scale
    _ultra_msaa = msaa
    _ultra_shadow_samples = shadow_samples
    if quality == 3 and render_budget_changed:
        get_viewport().msaa_3d = _ultra_msaa
        resize_world()
        _apply_ultra_shadow_filter()
    env.fog_depth_curve=Config.number("world.lighting","fog_curve",1.04,.1,4.)
    _focus_transition=Config.number("world.lighting","focus_transition",8.,.1,40.)
    var lamp_color:=Config.color("world.lighting","room_lamp_color",Color("ffbb76"))
    var lamp_energy:=Config.number("world.lighting","room_lamp_energy",.88,0.,5.)
    for lamp:OmniLight3D in lamps.get_children():
        lamp.light_color=lamp_color
        lamp.light_energy=lamp_energy
    _apply_look()

# A midpoint of 50 preserves the preset, with symmetric ratios on either side.
func _factor(key: String, maximum := 2.) -> float:
    return pow(maximum, (float(_effects.get(key, 50)) - 50.) / 50.)


func _shadow_reach() -> void:
    var distance: float
    if quality==0:
        distance=Config.number("world.lighting","light_shadow_distance",20.,5.,90.)
    elif quality==1 and compact_gpu():
        distance=Config.number("world.lighting","balanced_compact_shadow_distance",24.,5.,90.)
    else:
        distance=Config.number("world.lighting","shadow_distance",41.,5.,90.)
        if integrated_high(quality): distance = minf(distance, 30.)
    daylight.directional_shadow_max_distance = clampf(distance * _factor("shadow_distance"), 5., 90.)

# Change the budget only when opening or leaving the flat desktop. Repeated
# focus and tile changes must not reallocate render targets.
func _read_desktop_budget() -> void:
    var limit := Config.number("desktop.background", "render_percent", 100., 50., 100.) * .01
    if is_equal_approx(limit, _desktop_render_limit): return
    _desktop_render_limit = limit
    if _desktop: resize_world()


func set_desktop(showing: bool) -> void:
    if _desktop == showing: return
    _desktop = showing
    if _desktop_render_limit < 1. or (quality == 0 and compact_gpu()):
        resize_world()


# Scale only the world. Godot still draws the HUD, native app textures and
# pointer on the full-resolution canvas. LOD selection uses output pixels,
# so increase its tolerance as the internal pixel grid becomes coarser.
func resize_world() -> void:
    if not can_process(): return # Work Focus owns the render targets.
    var vp := get_viewport()
    var size := get_window().size
    if size.x<=0 or size.y<=0: return
    var budget := 0
    var compact := compact_gpu()
    if compact and quality == 0:
        if _desktop and size.x*size.y > 1920*1080:
            budget = DESKTOP_PIXELS if integrated_scene() else 960*540
        else:
            budget = LIGHT_PIXELS if integrated_scene() else 1152*648
    elif quality == 0:
        budget = 1920*1080
    elif quality == 1 and compact:
        budget = BALANCED_PIXELS if integrated_scene() else 1440*810
    elif integrated_high(quality):
        budget = HIGH_INTEGRATED_PIXELS
    var scale := clampf(sqrt(float(budget)/(size.x*size.y)),.1,1.) if budget else 1.
    var scaler := _scaling_mode
    if quality == 3 and cinematic_supported and (_ultra_scale < 1. or (_desktop and _desktop_render_limit < 1.)):
        scale = _ultra_scale
        scaler = Viewport.SCALING_3D_MODE_FSR
    scale = maxf(.1, scale * _render_percent * .01)
    if _desktop: scale = minf(scale, _desktop_render_limit)
    if vp.scaling_3d_mode != scaler: vp.scaling_3d_mode = scaler
    if not is_equal_approx(vp.scaling_3d_scale,scale): vp.scaling_3d_scale = scale
    if _discrete_high():
        # At Full HD and above, keep native detail within the high-refresh frame budget.
        var large := size.x * size.y >= HIGH_SCREEN_SPACE_AA_PIXELS
        var samples := Viewport.MSAA_DISABLED if large else Viewport.MSAA_4X
        var aa := Viewport.SCREEN_SPACE_AA_SMAA if large else Viewport.SCREEN_SPACE_AA_DISABLED
        if vp.msaa_3d != samples: vp.msaa_3d = samples
        if vp.screen_space_aa != aa: vp.screen_space_aa = aa
    var detail := 1.
    if quality == 0: detail = (5.5 if compact else 2.)/scale
    elif (quality == 1 and compact) or integrated_high(quality): detail = 4./scale
    elif quality == 3: detail = _ultra_detail
    vp.mesh_lod_threshold = detail
    if _bokeh == Bokeh.CIRCULAR: _set_cinematic_bokeh_quality()


func set_quality(value:int, cinematic_enabled := true, render_percent := 100) -> void:
    if _render_percent != render_percent:
        _render_percent = render_percent
        if quality == value: resize_world()
    var enhanced := value == 3 and cinematic_enabled and cinematic_supported
    if quality == value and cinematic == enhanced: return
    cinematic = enhanced
    if quality != value: _set_quality(value)
    _apply_look()


func _set_quality(value:int) -> void:
    quality=value
    var vp=get_viewport()
    var compact := value <= 1 and integrated_scene()
    _integrated_low = value == 0 and compact
    var shared_high := integrated_high(value)
    var lighting := "render_mode vertex_lighting;" if compact else _pixel_lighting
    if _scenery_lighting.code != lighting: _scenery_lighting.code = lighting
    var reduced := value == 0 or (value == 1 and compact_gpu())
    # Screen-space AA lets Forward+ finish tone mapping before the 4K
    # upscale. Spend the saved multisample bandwidth on a finer scene.
    if not _discrete_high():
        vp.msaa_3d = Viewport.MSAA_DISABLED if compact or shared_high else [Viewport.MSAA_DISABLED,Viewport.MSAA_2X,Viewport.MSAA_4X,_ultra_msaa][value]
        if compact and value == 1:
            vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
        elif (reduced or shared_high) and not compatibility:
            vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
        else:
            vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
    var ultra := value == 3
    # The angular filter collapses to a texel at contact and searches two
    # overlapping cascades. Spend those samples on one smooth PCF disk,
    # with the nearest quarter of the atlas covering the first six metres.
    daylight.directional_shadow_blend_splits=value<2
    daylight.light_angular_distance=0.
    daylight.directional_shadow_split_1=.148 if ultra else (.35 if shared_high else .24)
    daylight.directional_shadow_split_2=.338 if ultra else .426
    daylight.directional_shadow_split_3=.61 if ultra else .676
    daylight.shadow_normal_bias=.94 if ultra else 1.18
    edge.visible = not reduced and not shared_high
    if reduced or shared_high:
        # The smaller 16-bit atlas limits shadow traffic on shared memory.
        RenderingServer.directional_shadow_atlas_set_size(2048,true)
        _shadow_filter = RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW if value==0 else RenderingServer.SHADOW_QUALITY_SOFT_LOW
        if compact: _shadow_filter = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
        daylight.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if shared_high else DirectionalLight3D.SHADOW_ORTHOGONAL
    else:
        RenderingServer.directional_shadow_atlas_set_size(4096,false)
        _shadow_filter = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
        daylight.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if value==1 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    if ultra:
        _apply_ultra_shadow_filter()
    else:
        _shadow_blur=2. if shared_high else (2.35 if value==2 else (1.22 if compact else 1.))
    resize_world()


func _apply_ultra_shadow_filter() -> void:
    var dense := _ultra_shadow_samples != 16 and not compact_gpu() and not compatibility and not contact
    _shadow_filter = RenderingServer.SHADOW_QUALITY_SOFT_ULTRA if dense else RenderingServer.SHADOW_QUALITY_SOFT_HIGH
    # Godot multiplies the disk radius by four at 32 taps and three at 16 taps.
    _shadow_blur = .72 if dense else .96


func _apply_look() -> void:
    var skylight := quality == 3 and not compatibility
    env.ambient_light_source=Environment.AMBIENT_SOURCE_SKY if skylight else Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_sky_contribution=.34 if cinematic else (.18 if skylight else 1.)
    if atmosphere.get_shader_parameter("cinematic") != cinematic:
        atmosphere.set_shader_parameter("cinematic",cinematic)

    var levels := effect_defaults()
    levels.merge(_effects, true)
    # Keep the preset's shadow atlas and vary the filter radius in place.
    _shadow_reach()
    var softness := float(_effects.get("soft_shadows", 50)) / 50.
    var filter := _shadow_filter
    if softness == 0.:
        filter = RenderingServer.SHADOW_QUALITY_HARD
    elif compatibility and _effects.has("soft_shadows"):
        filter = RenderingServer.SHADOW_QUALITY_SOFT_LOW if softness <= 1. else RenderingServer.SHADOW_QUALITY_SOFT_HIGH
    # Reapplying even the same global filter stalls the render thread on the
    # next draw. Only a preset or kernel change needs this, never a blur drag.
    if quality >= 0 and filter != _applied_shadow_filter:
        RenderingServer.directional_soft_shadow_filter_set_quality(filter)
        _applied_shadow_filter = filter
    daylight.shadow_blur = _shadow_blur * (1.42 if cinematic else 1.) * softness

    var occlusion := float(levels.ambient_occlusion) / 50.
    var radius := _factor("ao_radius", 3.)
    env.ssao_enabled = occlusion > 0. and not contact
    env.ssao_intensity = (2.24 if cinematic else 2.) * occlusion
    env.ssao_radius = (.52 if quality == 3 else .70) * radius
    if contact:
        contact.visible = occlusion > 0.
        var shade := contact.mesh.material as ShaderMaterial
        shade.set_shader_parameter("radius", (.46 if quality == 3 else .70) * radius)
        shade.set_shader_parameter("strength", occlusion * (1.45 if cinematic else (1.22 if quality == 3 else 1.)))

    # Nearby surfaces share diffuse light using Godot's half-resolution SSIL.
    env.ssil_enabled = levels.global_illumination > 0
    env.ssil_intensity = float(levels.global_illumination) / 50.
    env.ssil_radius = 2.5 * _factor("gi_radius", 3.)
    _set_compact_samples(_integrated_low and (env.ssao_enabled or env.ssil_enabled))
    _apply_fog(levels.volumetric_fog)
    _apply_color(levels)
    _apply_bloom(levels.emissive_bloom)
    _apply_lens(levels)


func _set_compact_samples(enabled: bool) -> void:
    if _compact_samples == enabled: return
    _compact_samples = enabled
    # Godot halves the shared depth pass only when BOTH filters use Very Low.
    # Restore the project settings as soon as the last active pass stops.
    _screen_quality("ssao", RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, RenderingServer.environment_set_ssao_quality)
    _screen_quality("ssil", RenderingServer.ENV_SSIL_QUALITY_VERY_LOW, RenderingServer.environment_set_ssil_quality)


func _screen_quality(effect: String, minimum: int, setter: Callable) -> void:
    var path := "rendering/environment/%s/" % effect
    setter.call(minimum if _compact_samples else ProjectSettings.get_setting(path+"quality"),
        true if _compact_samples else ProjectSettings.get_setting(path+"half_size"),
        ProjectSettings.get_setting(path+"adaptive_target"),
        1 if _compact_samples else ProjectSettings.get_setting(path+"blur_passes"),
        ProjectSettings.get_setting(path+"fadeout_from"), ProjectSettings.get_setting(path+"fadeout_to"))


func _apply_fog(strength: int) -> void:
    # Keep the weather's distant haze intact. Volumetric density controls
    # extinction near the camera, while range limits how far it accumulates.
    env.volumetric_fog_enabled = strength > 0
    env.volumetric_fog_density = .125 * pow(strength / 100., 1.4)
    env.volumetric_fog_length = 8. + .8 * float(_effects.get("fog_range", 50))
    env.volumetric_fog_sky_affect = float(_effects.get("fog_sky", 50)) * .01
    env.volumetric_fog_ambient_inject = .45
    env.volumetric_fog_temporal_reprojection_amount = .76
    daylight.light_volumetric_fog_energy = float(_effects.get("fog_sunlight", 50)) * .032


func _apply_color(levels: Dictionary) -> void:
    env.tonemap_mode = Environment.TONE_MAPPER_ACES if levels.tone_mapping > 0 else Environment.TONE_MAPPER_LINEAR
    env.tonemap_white = 1. + 8. * float(levels.tone_mapping) / 100.
    var grade := float(levels.color_grading) / 50.
    var prefix := "compatibility_" if compatibility else ""
    var contrast := Config.number("world.lighting",prefix+"contrast",.92 if compatibility else 1.033,.2,3.)
    var saturation := Config.number("world.lighting",prefix+"saturation",.90 if compatibility else 1.055,0.,3.)
    env.adjustment_enabled = grade > 0.
    contrast *= _factor("grade_contrast", 1.55)
    saturation *= float(_effects.get("grade_saturation", 50)) / 50.
    env.adjustment_contrast = clampf(lerpf(1.,contrast,grade),.2,3.)
    env.adjustment_saturation = clampf(lerpf(1.,saturation,grade),0.,3.)


func _apply_bloom(strength: int) -> void:
    var emission := float(_effects.get("bloom_emission", 50)) * .01 if strength > 0 else 0.
    if bloom_emission != emission:
        bloom_emission = emission
        RenderingServer.global_shader_parameter_set(&"nooken_bloom_emission", emission)
    env.glow_enabled = strength > 0
    var intensity := Config.number("world.lighting","glow_intensity",.46,0.,2.)
    env.glow_intensity = minf(2., intensity * (1.32 if cinematic else 1.) * strength / 50.)
    # The same midpoint applies whether bloom was enabled by a preset or by
    # hand. Keep ordinary albedo below the cutoff for an isolated halo.
    env.glow_hdr_threshold = 1.45 * _factor("bloom_threshold", 2.6)
    env.glow_bloom = Config.number("world.lighting","glow_bloom",.018,0.,1.)
    # Move weight from the tight to the broad mip levels of the same blur chain.
    const TIGHT := [.88, .45, .07, 0., 0.]
    const WIDE := [0., .09, .25, .52, .54]
    var spread := float(_effects.get("bloom_spread", 50)) * .01
    for i in TIGHT.size():
        var weight := lerpf(TIGHT[i], WIDE[i], spread)
        if not is_equal_approx(env.get_glow_level(i), weight):
            env.set_glow_level(i, weight)


func _apply_lens(levels: Dictionary) -> void:
    # Godot converts sensitivity to luminance with a factor of .125 / ISO.
    # Center the meter on normal exposure and allow up to half a stop.
    var target := lens.auto_exposure_scale * lens.exposure_sensitivity / .125
    var span := pow(2., float(levels.hdr_lighting) / 200.)
    lens.auto_exposure_min_sensitivity = target / span
    lens.auto_exposure_max_sensitivity = target * span
    lens.auto_exposure_speed = .5 * _factor("hdr_response", 12.)
    lens.auto_exposure_enabled = levels.hdr_lighting > 0

    _focus_override = _effects.get("depth_of_field", -1)
    _focus_scale = _factor("focus_distance", 4.)
    _transition_scale = _factor("focus_transition", 4.)
    var strength := _focus_override / 50. if _focus_override >= 0 else 1.
    _focus_amount = minf(.5, Config.number("world.lighting","focus_amount",.049,0.,.5) * strength)
    var closeup := Config.number("world.lighting","cinematic_focus_amount",.20,0.,MAX_CINEMATIC_FOCUS)
    # Leave room to adjust strong bokeh without exceeding the blur budget.
    _cinematic_focus_amount = closeup * minf(1., strength)
    if strength > 1.:
        _cinematic_focus_amount = lerpf(closeup, minf(closeup * 2., MAX_CINEMATIC_FOCUS), strength - 1.)
    _last_focus_distance = -1.


func _set_bokeh(enabled: bool, circular := false) -> void:
    var mode := Bokeh.CIRCULAR if circular else (Bokeh.COMPACT if enabled and _integrated_low else Bokeh.DEFAULT)
    if _bokeh == mode: return
    _bokeh = mode
    const CAMERA := "rendering/camera/depth_of_field/depth_of_field_"
    if mode == Bokeh.COMPACT:
        # Half-resolution box blur keeps small blur radii visible at six samples.
        RenderingServer.camera_attributes_set_dof_blur_bokeh_shape(RenderingServer.DOF_BOKEH_BOX)
        RenderingServer.camera_attributes_set_dof_blur_quality(RenderingServer.DOF_BLUR_QUALITY_VERY_LOW,false)
    elif mode == Bokeh.CIRCULAR:
        # Godot gathers circular bokeh in a single half-resolution pass.
        RenderingServer.camera_attributes_set_dof_blur_bokeh_shape(RenderingServer.DOF_BOKEH_CIRCLE)
        _set_cinematic_bokeh_quality()
    else:
        RenderingServer.camera_attributes_set_dof_blur_bokeh_shape(ProjectSettings.get_setting(CAMERA+"bokeh_shape"))
        RenderingServer.camera_attributes_set_dof_blur_quality(ProjectSettings.get_setting(CAMERA+"bokeh_quality"),
            ProjectSettings.get_setting(CAMERA+"use_jitter"))


func _set_cinematic_bokeh_quality() -> void:
    var size := get_window().size
    # Use a sparser disk at large desktop sizes to bound the number of samples.
    var filter := RenderingServer.DOF_BLUR_QUALITY_MEDIUM
    if size.x*size.y>CINEMATIC_MEDIUM_PIXELS: filter=RenderingServer.DOF_BLUR_QUALITY_LOW
    RenderingServer.camera_attributes_set_dof_blur_quality(filter,false)


func _exit_tree() -> void:
    _set_compact_samples(false)
    _set_bokeh(false)
    if bloom_emission > 0.:
        RenderingServer.global_shader_parameter_set(&"nooken_bloom_emission", 0.)
    if quality >= 0 and _applied_shadow_filter != _shadow_filter:
        RenderingServer.directional_soft_shadow_filter_set_quality(_shadow_filter)
    _applied_shadow_filter = -1

func focus(distance:float,blur:bool,allow_cinematic := true) -> void:
    # Tighten screen-space LOD error only on close inspection. The normal
    # walking camera and the island overview keep their geometry budget.
    if quality==3 and can_process():
        var detail := lerpf(.70,1.,smoothstep(5.,10.,distance))
        if not is_equal_approx(detail,_ultra_detail):
            _ultra_detail=detail
            get_viewport().mesh_lod_threshold=detail
    if _focus_override >= 0:
        blur = blur and _focus_override > 0 and _blur_supported()
    else:
        blur = blur and distance_blur_available(quality)
    if room and exterior_depth.is_valid():
        var boundary: float = exterior_depth.call()
        if compatibility: return
        var far_only := blur and boundary > 0.
        var bokeh := far_only and cinematic and _cinematic_focus_amount > 0.
        _set_bokeh(far_only,bokeh)
        if lens.dof_blur_near_enabled: lens.dof_blur_near_enabled = false
        if lens.dof_blur_far_enabled != far_only: lens.dof_blur_far_enabled = far_only
        if far_only:
            # Keep the entire room and the glass sharp. A distant skyline
            # needs much less defocus than a close-up on the island.
            var amount := maxf(_focus_amount,_cinematic_focus_amount * .37) if bokeh else _focus_amount
            var depth := boundary * maxf(1., _focus_scale)
            var transition := _focus_transition * _transition_scale
            if not is_equal_approx(lens.dof_blur_far_distance,depth): lens.dof_blur_far_distance = depth
            if not is_equal_approx(lens.dof_blur_far_transition,transition): lens.dof_blur_far_transition = transition
            if not is_equal_approx(lens.dof_blur_amount,amount): lens.dof_blur_amount = amount
            _last_focus_distance = -1.
        return
    if compatibility: return
    var enabled := blur and not room
    # The camera already tracks the player or inspection target. Keep that
    # plane clear and ease out the shallow focus toward the island overview.
    var emphasis := 0.
    if enabled and cinematic and allow_cinematic and _cinematic_focus_amount>0.:
        emphasis=1.-smoothstep(12.,24.,distance)
    var closeup := emphasis>0.
    _set_bokeh(enabled,closeup)
    if lens.dof_blur_far_enabled!=enabled: lens.dof_blur_far_enabled=enabled
    if lens.dof_blur_near_enabled!=closeup: lens.dof_blur_near_enabled=closeup
    if not enabled: return
    if is_equal_approx(_last_focus_distance,distance) and is_equal_approx(_last_focus_emphasis,emphasis): return
    _last_focus_distance=distance
    _last_focus_emphasis=emphasis
    var sharp_band := 1.25+.10*distance
    lens.dof_blur_far_distance=(distance+lerpf(6.8,sharp_band,emphasis))*_focus_scale
    lens.dof_blur_far_transition=lerpf(_focus_transition,5.8,emphasis)*_transition_scale
    var amount := _focus_amount
    if closeup:
        amount=lerpf(minf(amount,MAX_CINEMATIC_FOCUS),_cinematic_focus_amount,emphasis)
        lens.dof_blur_near_distance=maxf(.12,(distance-lerpf(5.,sharp_band,emphasis))*_focus_scale)
        lens.dof_blur_near_transition=minf(4.*_transition_scale,.85*lens.dof_blur_near_distance)
    lens.dof_blur_amount=amount

func apply(value:float,inside:bool):
    evening=value
    room=inside
    lamps.visible=room
    atmosphere.set_shader_parameter("evening",value)
    atmosphere.set_shader_parameter("interior",inside)
    env.sky.sky_material=atmosphere
    var sweet=sin(value*PI)
    var ambient_day:=Config.color("world.lighting","ambient_day_color",Color("c9e3ff"))
    var ambient_night:=Config.color("world.lighting","ambient_night_color",Color("8089d6"))
    env.ambient_light_color=ambient_day.lerp(ambient_night,value)
    # Cool skylight in shade, with reflected rose light at sundown.
    env.ambient_light_color *= Color(.77+.21*sweet,.83,.99).lerp(Color.WHITE,value*value)
    var ambient_energy:=Config.number("world.lighting","ambient_day_energy",.58,0.,5.)
    env.ambient_light_energy=ambient_energy if room else lerpf(ambient_energy,Config.number("world.lighting","ambient_night_energy",.39,0.,5.),value)
    env.fog_depth_begin=Config.number("world.lighting","fog_start",12.,0.,100.)
    env.fog_depth_end=Config.number("world.lighting","fog_end",86.,env.fog_depth_begin+1.,170.)
    env.fog_density=Config.number("world.lighting","fog_density",.87,0.,1.)
    var fog_day:=Config.color("world.lighting","fog_day_color",Color("9fc3e7"))
    var fog_sunset:=Config.color("world.lighting","fog_sunset_color",Color("ff9ca5"))
    var fog_night:=Config.color("world.lighting","fog_night_color",Color("44659a"))
    env.fog_light_color=fog_day.lerp(fog_sunset,sweet*.94).lerp(fog_night,value*value*value)
    var exposure:=Config.number("world.lighting","exposure",.82,.05,3.)
    env.tonemap_exposure=exposure+value*Config.number("world.lighting","night_exposure_boost",.125,0.,2.)
    env.tonemap_exposure *= _factor("tone_exposure")
    var sun_day:=Config.color("world.lighting","sun_day_color",Color("ffe6b9"))
    var sun_sunset:=Config.color("world.lighting","sun_sunset_color",Color("ff9f64"))
    var sun_night:=Config.color("world.lighting","sun_night_color",Color("b4caff"))
    daylight.light_color=sun_day.lerp(sun_sunset,sweet*.84).lerp(sun_night,value*value)
    var sun_energy:=Config.number("world.lighting","room_sun_energy",1.07,0.,5.) if room else Config.number("world.lighting","sun_energy",1.54,0.,5.)
    # Expand the direct light range before applying night, weather and room tint.
    sun_energy *= 1. + .6 * float(_effects.get("hdr_lighting", 0)) / 100.
    daylight.light_energy=sun_energy*(1.-value*Config.number("world.lighting","sun_night_dimming",.832,0.,1.))
    if compatibility:
        env.ambient_light_energy *= 1.30
        env.tonemap_exposure *= 1.12
        daylight.light_energy *= .80
    daylight.rotation_degrees=Vector3(-53. if room else -47.+sweet*26.,-36.-value*26.,0.)
    atmosphere.set_shader_parameter("key_direction",daylight.basis.z)
    atmosphere.set_shader_parameter("key_color",daylight.light_color)
    bounce.light_energy=.17 if room else .087+sweet*.044-value*.034
    bounce.light_color=Color("ffd6ac" if room else "fff3cd").lerp(Color("c5d9ff"),value)
    var vignette_amount:=Config.number("world.lighting","room_vignette",.113,0.,.5) if room else Config.number("world.lighting","outdoor_vignette",.085,0.,.5)
    vignette.set_shader_parameter("amount",vignette_amount)
    applied.emit()
