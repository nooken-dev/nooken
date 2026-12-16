shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// The portable model carries a linear tint on each carved face. UV.x tags
// stone, foliage, metal or light so the entire frame needs a single draw.
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float metal = step(0.3, UV.x);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 tint = COLOR.rgb;
	// Thin, broken strata in the limestone. Work in local coordinates so
	// the pigments stay attached when the instrument is moved or rescaled.
	vec2 p = vec2(local_pos.x + 0.61 * local_pos.z, local_pos.y - 0.17 * local_pos.z);
	float grain = sin(dot(p, vec2(4.2, -12.3))) + 0.56 * sin(dot(p, vec2(12.0, 21.6)));
	float stratum = smoothstep(0.48, 0.61, sin(p.y * 27.0 + grain) + grain * 0.74);
	float stone_color = 0.955 + 0.032 * grain + 0.052 * stratum;
	float gilt_color = 1.04 + 0.13 * smoothstep(0.40, 0.46, grain);
	tint *= mix(stone_color, gilt_color, metal);
	// The underside of the vault and insides of the piers hold cool
	// shade even when the renderer disables real-time shadows.
	float corner = max(abs(local_pos.x), abs(local_pos.z));
	float inside = (1.0 - smoothstep(1.83, 3.15, corner)) * step(local_pos.y, 5.72);
	tint *= mix(vec3(1.0), vec3(0.61, 0.72, 0.82), inside * (1.0 - metal));
	ALBEDO = tint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = tint * vec3(0.004, 0.048, 0.19);
	EMISSION += tint * metal * (0.10 + 0.3 * (1.0 - smoothstep(0.03, 0.31, facing)));
	if (UV.x > 0.83) {
		// A tiny sun inside its astrolabe. A sharp glass rim survives low
		// resolution rendering without requiring a bloom pass or extra light.
		ALBEDO = vec3(0.0);
		EMISSION = mix(vec3(1.35, 0.27, 0.037), vec3(1.6, 1.11, 0.51),
			smoothstep(0.25, 0.84, facing));
		EMISSION += vec3(0.44, 0.36, 0.2) * (1.0 - smoothstep(0.15, 0.34, facing));
	}
}

void light() {
	float facing = dot(NORMAL, LIGHT);
	float sun = 0.45 * smoothstep(-0.03, 0.19, facing) + 0.55 * max(facing, 0.0);
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * (sun / PI);
	if (UV.x > 0.3 && UV.x < 0.8) {
		float gleam = max(0.0, dot(NORMAL, normalize(LIGHT + VIEW)));
		SPECULAR_LIGHT += ATTENUATION * LIGHT_COLOR * ALBEDO * (0.4 * smoothstep(0.91, 0.98, gleam));
	}
}
