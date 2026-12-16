shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://canopy/wind.gdshaderinc"
uniform sampler2D sprays : filter_linear_mipmap, repeat_disable;
uniform vec4 shade : source_color = vec4(0.082, 0.255, 0.211, 1.0);
uniform vec4 body : source_color = vec4(0.227, 0.52, 0.226, 1.0);
uniform vec4 sun : source_color = vec4(0.668, 0.819, 0.235, 1.0);
uniform vec4 edge : source_color = vec4(0.92, 0.93, 0.47, 1.0);

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX += breeze(VERTEX, p, COLOR.b * (0.6 + 0.5 * COLOR.g), TIME);
}

void fragment() {
	vec4 brush = texture(sprays, UV);
	ALPHA = brush.a;
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	float key = COLOR.r + (brush.r - 0.45) * 0.43 + (brush.g - 0.56) * 0.12;
	vec3 pigment = mix(shade.rgb, body.rgb, smoothstep(0.03, 0.49, key));
	pigment = mix(pigment, sun.rgb, smoothstep(0.43, 0.88, key));
	ALBEDO = mix(pigment, edge.rgb, smoothstep(0.89, 1.13, key));
}

void light() {
	// Cluster normals retain the canopy volume on both sides of a spray.
	float d = dot(NORMAL, LIGHT);
	float key = 0.28 + 0.68 * smoothstep(-0.51, 0.84, d);
	DIFFUSE_LIGHT += key * LIGHT_COLOR * ATTENUATION / PI;
}
