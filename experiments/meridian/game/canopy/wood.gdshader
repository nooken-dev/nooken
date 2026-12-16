shader_type spatial;
render_mode specular_disabled;
#include "res://canopy/wind.gdshaderinc"
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;

varying float moss;

void vertex() {
	moss = 1.0 - smoothstep(0.05, 1.28, VERTEX.y);
	VERTEX += breeze(VERTEX, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, 0.0, TIME);
}

void fragment() {
	vec3 mark = texture(grain, UV).rgb;
	vec3 pigment = COLOR.rgb * (0.6 + 0.76 * mark.r);
	pigment = mix(pigment, vec3(0.39, 0.208, 0.115), mark.g * 0.52);
	ALBEDO = mix(pigment, vec3(0.168, 0.214, 0.066), mark.b * (0.14 + 0.66 * moss));
}

void light() {
	float d = dot(LIGHT, NORMAL);
	float key = 0.39 * smoothstep(-0.09, 0.25, d) + 0.61 * max(d, 0.0);
	DIFFUSE_LIGHT += key * LIGHT_COLOR * ATTENUATION / PI;
}
