shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#define AUTHORED_NORMAL_MAP
#include "res://assets/shaders/material_effects.gdshaderinc"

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
		bool mouth = UV2.y > .64;
		float amount = mouth ? max(lips.x, lips.y) : (UV2.x < .5 ? lids.x : lids.y);
		float row = mouth ? float(lips.y > lips.x) : float(lids.z * max(0., 2. * amount - 1.) > .2);
		float pose = clamp(amount, 0., 1.) * 9.;
		vec2 tile = vec2(.1, .5);
		vec2 uv = (UV2 + vec2(floor(pose), row)) * tile;
		// Use the derivatives of the projection, independent of tile selection.
		vec2 dx = dFdx(UV2) * tile;
		vec2 dy = dFdy(UV2) * tile;
		vec4 a = textureGrad(expression_map, uv, dx, dy);
		vec4 b = textureGrad(expression_map, uv + vec2(.1, 0.), dx, dy);
		vec4 feature = mix(a, b, fract(pose));
		paint = mix(paint, feature.rgb, feature.a);
	}
	ALBEDO = paint;
	ROUGHNESS = .77;
#ifndef MATERIAL_NO_NORMAL_MAP
	NORMAL_MAP = texture(normal_map, UV).rgb;
#ifdef MATERIAL_RELIEF
	NORMAL_MAP_DEPTH = 2. * nooken_normal_mapping;
#endif
#endif
	EMISSION = ALBEDO * .07;
	FINISH_PAINT(vec3(UV * 3., 0.), lids.x >= 0. ? .82 : .32)
}
