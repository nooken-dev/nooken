shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;

uniform vec3 tint : source_color = vec3(0.025, 0.29, 0.205);
uniform float phase = 0.0;

void vertex() {
	float t = UV.x;
	float s = UV.y;
	float wave = t * 6.87 - TIME * 3.68 + s * 1.1 + phase;
	float fold = sin(wave);
	float flutter = sin(2.3 * wave - 1.3 * s);
	VERTEX.y += t * (0.147 * fold + 0.041 * flutter);
	VERTEX.x -= t * (0.074 + 0.057 * cos(wave));
	VERTEX.z += t * (0.183 * cos(wave) + 0.036 * flutter);
	NORMAL = normalize(NORMAL + vec3(0.55 * t * fold, -0.18 * t * cos(wave), 0.0));
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	float t = UV.x;
	float s = UV.y;
	float edge = min(s, 1.0 - s);
	float hem = 1.0 - 0.58 * edge - t;
	// A rising sun in a broken compass ring. The points follow the same
	// compass axes as the dials carved into the workstation.
	vec2 p = vec2((t - 0.311) * 2.24, s - 0.5);
	float r = length(p);
	float disc = r - 0.112;
	float ring = abs(r - 0.222) - 0.019;
	vec2 ray = abs(p);
	float spoke = abs(max(ray.x, ray.y) - 0.259) + 1.75 * min(ray.x, ray.y) - 0.104;
	float mark = min(min(disc, ring), spoke);
	float binding = min(abs(edge - 0.066) - 0.014, abs(hem - 0.055) - 0.009);
	float trim = min(binding, abs(t - 0.049) - 0.009);
	float ink = min(mark, trim);
	float aa = max(0.0001, 0.68 * fwidth(ink));
	vec3 dye = tint * (0.84 + 0.25 * (1.0 - t));
	dye *= 1.0 - 0.35 * (1.0 - smoothstep(0.025, 0.035, edge));
	ALBEDO = mix(dye, vec3(1.0, 0.798, 0.425), 1.0 - smoothstep(-aa, aa, ink));
	EMISSION = ALBEDO * 0.21;
	ROUGHNESS = 1.0;
}
