shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D iris_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform vec2 gaze = vec2(0.0);

void fragment() {
	// Each eye has its own half of the atlas. Leave its lid edge fixed.
	vec2 cell = vec2(fract(UV.x * 2.0), UV.y);
	float travel = 1.0 - smoothstep(.16, .37, length(cell - vec2(.5)));
	ALBEDO = texture(iris_map, UV - travel * gaze * vec2(.043, -.086)).rgb;
	ROUGHNESS = .47;
	SPECULAR = .22;
	EMISSION = ALBEDO * .07;
}
