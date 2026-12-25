shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Kitt's UVs keep the painted strands and irises on the deforming surface.
// The export packs the material class and roughness into the second UV.
uniform sampler2D coat : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	bool fur = UV2.x < 0.25;
	bool eye = !fur && UV2.x < 0.75;
	vec3 base = UV2.x < 0.75 ? texture(coat, UV, -0.35).rgb : COLOR.rgb;
	ALBEDO = base;
	ROUGHNESS = 1.0 - UV2.y;
	SPECULAR = eye ? 0.42 : 0.17;
	// Soft grazing light on the tufts. Keep the pale muzzle and brow markings.
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	EMISSION = base * (fur ? 0.11 + 0.23 * grazing * grazing : 0.07);
	if (eye) {
		// A small skylight reflection follows the curved eye as Kitt looks around.
		vec3 reflected = reflect(-VIEW, NORMAL);
		float gleam = max(0.0, dot(reflected, normalize(vec3(-0.39, 0.46, 0.8))));
		EMISSION += vec3(0.90, 0.84, 0.76) * smoothstep(0.977, 0.996, gleam);
	}
}
