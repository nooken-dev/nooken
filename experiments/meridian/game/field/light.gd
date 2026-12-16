extends WorldEnvironment

const SUN := Vector3(-0.63, 0.71, 0.32)
const CLOUDS := preload("res://field/alpine.png")
var light := DirectionalLight3D.new()
var rock := ShaderMaterial.new()
var earth := ShaderMaterial.new()
var sea := ShaderMaterial.new()
var brush: Texture2D
var evening := false


func _ready() -> void:
	var dome := Sky.new()
	dome.sky_material = ShaderMaterial.new()
	dome.radiance_size = Sky.RADIANCE_SIZE_32
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = dome
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.fog_enabled = true
	environment.fog_sky_affect = 0.0
	environment.fog_aerial_perspective = 0.0
	light.name = "WestSun"
	light.shadow_enabled = true
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	light.directional_shadow_split_1 = 0.34
	light.directional_shadow_max_distance = 47.0
	light.shadow_bias = 0.044
	light.shadow_normal_bias = 1.5
	light.shadow_blur = 1.25
	add_child(light)
	brush = _paint_texture()
	rock.shader = preload("res://field/pigment.gdshader")
	earth.shader = rock.shader
	sea.shader = preload("res://field/water.gdshader")
	rock.set_shader_parameter("structure", 1.0)
	for mat in [rock, earth, sea]:
		mat.set_shader_parameter("brush", brush)
	_set_light(false)


func set_evening(on: bool) -> void:
	if evening == on:
		return
	evening = on
	_set_light(on)


func _set_light(on: bool) -> void:
	var sky_paint: ShaderMaterial = environment.sky.sky_material
	if on:
		sky_paint.shader = preload("res://field/blue_hour.gdshader")
		sky_paint.set_shader_parameter("painting",load("res://field/blue_hour.png"))
	else:
		sky_paint.shader = preload("res://field/sky.gdshader")
		sky_paint.set_shader_parameter("painting",CLOUDS)
	environment.ambient_light_color = Color("869fe9") if on else Color("aecbfb")
	environment.ambient_light_energy = 0.39 if on else 0.47
	environment.fog_light_color = Color("6966ac") if on else Color("9fcbee")
	environment.fog_density = 0.0056 if on else 0.0027
	environment.fog_light_energy = 0.44 if on else 0.89
	var direction := Vector3(-0.54,0.29,-0.82) if on else SUN
	light.basis = Basis.looking_at(-direction.normalized(),Vector3.UP)
	light.light_color = Color("ff9d80") if on else Color("fff0cc")
	light.light_energy = 0.44 if on else 1.11
	sea.set_shader_parameter("evening",on)


func _paint_texture() -> Texture2D:
	var data := Image.create_empty(256, 256, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = 89102
	noise.frequency = 0.04
	noise.fractal_octaves = 4
	var r := noise.get_seamless_image(256, 256)
	noise.seed = 75001
	noise.frequency = 0.12
	var g := noise.get_seamless_image(256, 256)
	noise.frequency = 0.41
	var b := noise.get_seamless_image(256, 256)
	for y in 256:
		for x in 256:
			data.set_pixel(x, y, Color(r.get_pixel(x,y).r, g.get_pixel(x,y).r, b.get_pixel(x,y).r))
	data.generate_mipmaps()
	return ImageTexture.create_from_image(data)
