extends RefCounted
## Painted scenery, furniture and people share these parameters, including new
## placements and cutaway copies. Sliders update uniforms without walking the
## scene or recompiling the shaders for each tick.

const CONTROLS := ["pbr_materials", "normal_mapping", "procedural_noise",
	"subsurface_scattering", "fresnel_rim_light", "ground_detail"]
const TUNING := ["ground_scale", "ground_wetness", "pbr_roughness", "normal_scale",
	"noise_scale", "scattering_depth", "rim_width"]
const PARAMETERS := CONTROLS + TUNING
const SECONDARY := {"pbr_materials":"pbr_roughness", "normal_mapping":"normal_scale",
	"procedural_noise":"noise_scale"}
static var _effects: ShaderInclude = preload("res://assets/shaders/material_effects.gdshaderinc")
static var _stock := _effects.code
static var _ground: ShaderInclude = preload("res://assets/shaders/ground_detail.gdshaderinc")
static var _ground_active := false
static var _values := {}
static var _relief: Texture2D
static var _defines := ""


static func apply(_stage: Node, overrides: Dictionary) -> void:
	if _values.is_empty() and not PARAMETERS.any(func(key): return overrides.has(key)): return
	for key: String in PARAMETERS:
		var fallback := 50 if key in TUNING or key == "ground_detail" or (
			SECONDARY.has(key) and overrides.has(SECONDARY[key])) else -1
		var amount := clampf(float(overrides.get(key, fallback)), -1., 100.)
		amount = amount * .01 if amount >= 0. else -1.
		if _values.get(key) == amount: continue
		# Convert sizes to texture frequencies once per edit. The midpoint
		# leaves the brush scale intact, the extremes span four octaves.
		var uniform := amount
		if key in ["ground_scale", "normal_scale", "noise_scale"]:
			uniform = pow(2., 2. - 4. * amount)
		elif key == "rim_width":
			uniform = 1.25 * pow(2., 4. * (1. - amount))
		var name := StringName("nooken_" + key)
		if not _values.has(key):
			RenderingServer.global_shader_parameter_add(name, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, uniform)
		else:
			RenderingServer.global_shader_parameter_set(name, uniform)
		_values[key] = amount

	# All ground batches share the same uniforms. Bind these once, even when
	# comparing and resetting, so a ground slider never rebuilds a material.
	if not _ground_active:
		_ground_active = true
		_ground.code = "#define GROUND_TUNING\n" + _ground.code
	var custom: bool = _values.pbr_materials >= 0. or _values.normal_mapping >= 0. \
		or _values.procedural_noise >= 0. or _values.subsurface_scattering > 0. \
		or _values.fresnel_rim_light > 0.
	# Writing SSS_STRENGTH requests an extra render pass even at strength zero.
	# Compile it out when idle, and restore the exact stock shaders on reset.
	var defines := "#define MATERIAL_EFFECTS\n" if custom else ""
	if _values.subsurface_scattering > 0.:
		defines += "#define MATERIAL_SCATTER\n"
	if _values.normal_mapping > 0.:
		if not _relief: _prepare_relief()
		defines += "#define MATERIAL_RELIEF\n"
	elif _values.normal_mapping == 0.:
		defines += "#define MATERIAL_NO_NORMAL_MAP\n"
	if _defines != defines:
		_defines = defines
		_effects.code = defines + _stock


static func _prepare_relief() -> void:
	# Use the same seamless brush marks as the colour pass. Bake once on first
	# use and renormalize the mip levels for oblique and distant surfaces.
	var strokes := load("res://world/scenery/strokes.res") as Texture2D
	var image := strokes.get_image()
	image.clear_mipmaps()
	image.bump_map_to_normal_map(6.)
	image.generate_mipmaps(true)
	_relief = ImageTexture.create_from_image(image)
	RenderingServer.global_shader_parameter_add(&"nooken_brush_normals",
		RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _relief)
