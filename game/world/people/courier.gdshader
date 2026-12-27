shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://world/people/kitt_expression.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D expression_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Only Head has the portrait projection. The first row contains relaxed lids
// and the open jaw. The second has smiling lids and rounded lips.
instance uniform vec3 lids = vec3(-1.0);
instance uniform vec2 lips = vec2(0.0);

void fragment() {
	vec3 paint = texture(albedo_map, UV).rgb;
	if (lids.x >= 0.0) {
		vec4 feature = kitt_portrait(expression_map, UV2, lids, lips);
		paint = mix(paint, feature.rgb, feature.a);
		NORMAL_MAP_DEPTH = 1. - kitt_purse(UV2, lips, feature.a);
	}
	ALBEDO = paint;
	ROUGHNESS = .77;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	EMISSION = ALBEDO * .07;
}
