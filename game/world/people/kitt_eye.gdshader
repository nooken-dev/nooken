shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D iris_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform vec2 gaze = vec2(0.0);

void fragment() {
	float travel = 1.0 - smoothstep(.24, .41, length(UV - vec2(.5)));
	ALBEDO = texture(iris_map, UV - travel * gaze * vec2(.13, -.14)).rgb;
	ROUGHNESS = .37;
	SPECULAR = .31;
	EMISSION = ALBEDO * .07;
}
