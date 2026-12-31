extends RefCounted
## Painted scenery, furniture and people share these parameters, including new
## placements and cutaway copies. Sliders update uniforms without walking the
## scene or recompiling the shaders for each tick.

const CONTROLS := ["pbr_materials", "normal_mapping", "procedural_noise",
	"subsurface_scattering", "fresnel_rim_light"]
static var _effects: ShaderInclude = preload("res://assets/shaders/material_effects.gdshaderinc")
static var _stock := _effects.code
static var _values := {}
static var _relief: Texture2D
static var _defines := ""


static func apply(_stage: Node, overrides: Dictionary) -> void:
	if _defines.is_empty() and not CONTROLS.any(func(key): return overrides.has(key)): return
	var custom := false
	for key: String in CONTROLS:
		var amount := clampf(float(overrides[key]), 0., 100.) * .01 if overrides.has(key) else -1.
		# Disabling the stock highlights, grain or Kitt's normal map also
		# needs an override. Scattering and rim light are off by default.
		custom = custom or amount > 0. or (
			amount == 0. and key in ["pbr_materials", "normal_mapping", "procedural_noise"])
		var name := StringName("nooken_" + key)
		if not _values.has(key):
			RenderingServer.global_shader_parameter_add(name, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, amount)
		elif _values[key] != amount:
			RenderingServer.global_shader_parameter_set(name, amount)
		_values[key] = amount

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
