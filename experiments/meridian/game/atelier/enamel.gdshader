shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Four finishes on one static mesh. All paint coordinates are object local.
varying vec3 p;

void vertex() {
	p = VERTEX;
}

void fragment() {
	vec3 tint = COLOR.rgb;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float glint = 1.0 - smoothstep(0.05, 0.37, facing);
	if (UV.x < 0.12) {
		// The grain follows the rails and runs up the legs.
		vec2 uv = p.xy;
		if (p.y < 0.62 || p.y > 1.1) {
			uv = p.yx;
		}
		float knot = 1.5 * sin(uv.x * 13.0 + 9.0 * p.z);
		float grain = sin(uv.y * 222.0 + 143.0 * p.z + knot) + 0.57 * sin(uv.x * 6.0 + uv.y * 67.0);
		float weight = 1.0 - smoothstep(0.004, 0.024, fwidth(uv.y) + fwidth(p.z));
		tint *= mix(1.0, 0.94 + grain * 0.059 + 0.107 * smoothstep(0.03, 0.12, grain), weight);
	}
	float metal = step(0.39, UV.x) * (1.0 - step(0.61, UV.x));
	ALBEDO = tint;
	ROUGHNESS = 1.0;
	EMISSION = tint * (0.04 + 0.16 * glint + metal * (0.135 + 0.34 * glint));
	if (UV.x > 0.85) {
		ALBEDO = vec3(0.0);
		EMISSION = tint * (1.15 + 0.37 * facing);
	}
}

void light() {
	float d = dot(NORMAL, LIGHT);
	float key = 0.43 * smoothstep(-0.07, 0.20, d) + 0.56 * max(0.0, d);
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * key / PI;
	float metal = step(0.39, UV.x) * (1.0 - step(0.61, UV.x));
	float glint = smoothstep(0.89, 0.965, dot(NORMAL, normalize(VIEW + LIGHT)));
	SPECULAR_LIGHT += ATTENUATION * LIGHT_COLOR * ALBEDO * glint * (0.04 + 0.31 * metal);
}
