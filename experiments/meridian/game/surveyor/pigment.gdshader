shader_type spatial;
render_mode cull_disabled, specular_disabled;

// The mesh carries linear pigments and local occlusion. A broad transition
// keeps the shadow edge soft on curved features, with a warm light-facing band.
void fragment() {
	ALBEDO = COLOR.rgb;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}

void light() {
	float n = dot(NORMAL, LIGHT);
	float fill = smoothstep(-0.20, 0.20, n);
	float key = smoothstep(0.24, 0.85, n);
	vec3 pigment = mix(vec3(0.82, 0.90, 1.0), vec3(1.0, 0.98, 0.91), key);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * pigment * (0.56 * fill + 0.36 * key) / PI;
}
