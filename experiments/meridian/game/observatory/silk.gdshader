shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;

// UV.x is normalized length measured down from a fixed brass staff. UV.y
// runs across the fabric. A travelling gust follows the hand-cut hems.
void vertex() {
	float t = UV.x;
	float s = UV.y;
	float pin = t * t;
	float wave = t * 7.2 - TIME * 3.2 + sign(VERTEX.x) * 0.87 + step(1.7, VERTEX.z);
	float turn = sin(wave + s * 2.7);
	VERTEX.x += pin * (0.31 + 0.19 * sin(wave));
	VERTEX.y += pin * (0.18 + 0.11 * turn);
	VERTEX.z += t * (0.18 * turn + 0.061 * sin(wave * 1.7 - s * 2.2));
	NORMAL = normalize(NORMAL + vec3(-t * 0.42 * cos(wave + s * 2.7), t * 0.14 * cos(wave), 0.0));
}

// An inlaid four-point wind rose framed by two lines of saffron thread.
void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec2 p = vec2(abs(UV.y - 0.5), abs(UV.x - 0.31) * 3.0);
	float rose = p.x + p.y * 0.55;
	float ink = min(abs(rose - 0.189) - 0.026, rose - 0.079);
	ink = min(ink, abs(p.x - 0.419) - 0.019);
	ink = min(ink, abs(UV.x - 0.74) - 0.011);
	float aa = max(0.001, fwidth(ink) * 0.68);
	float trim = 1.0 - smoothstep(-aa, aa, ink);
	ALBEDO = mix(COLOR.rgb, vec3(1.0, 0.76, 0.327), trim);
	EMISSION = ALBEDO * vec3(0.37, 0.235, 0.14);
	ROUGHNESS = 1.0;
}
