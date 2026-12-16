shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://canopy/wind.gdshaderinc"
uniform sampler2D stamp : filter_linear_mipmap, repeat_disable;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX += transpose(MODEL_NORMAL_MATRIX) * breeze(VERTEX, p, COLOR.a, TIME);
	float tint = 0.5 + 0.5 * sin(dot(MODEL_MATRIX[3].xz, vec2(2.69, 1.13)));
	COLOR.rgb *= mix(vec3(0.86, 0.94, 1.07), vec3(1.12, 1.06, 0.91), tint);
}

void fragment() {
	vec4 brush = texture(stamp, UV);
	ALPHA = brush.a;
	ALPHA_SCISSOR_THRESHOLD = 0.39;
	ALBEDO = COLOR.rgb * (0.49 + brush.rgb);
}

void light() {
	float d = dot(NORMAL, LIGHT);
	float key = 0.20 + 0.77 * smoothstep(-0.32, 0.88, d);
	DIFFUSE_LIGHT += key * LIGHT_COLOR * ATTENUATION / PI;
}
