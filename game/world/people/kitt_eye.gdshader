shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://world/people/kitt_expression.gdshaderinc"

uniform sampler2D iris_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform vec2 gaze = vec2(0.0);
instance uniform vec2 blink = vec2(0.0);

void fragment() {
	ALBEDO = kitt_eye(iris_map, UV, gaze, blink);
	ROUGHNESS = .47;
	SPECULAR = .22;
	EMISSION = ALBEDO * .07;
}
