shader_type spatial;
render_mode cull_disabled;

uniform vec4 dye : source_color;
uniform vec4 white : source_color;
uniform vec4 trim : source_color;
uniform float side;
varying float span;

void vertex() {
	span = clamp(0.5 + VERTEX.x * side / 0.56, 0.0, 1.0);
	float phase = 8.4 * span - 10.3 * TIME + side + 1.12 * UV.y;
	float fold = 0.079 * sin(phase) + 0.021 * sin(1.8 * phase);
	VERTEX.z += span * fold;
	VERTEX.y += span * (0.042 * sin(phase * 0.61) - 0.052 * span);
	float slope = fold + 8.4 * span * (0.079 * cos(phase) + 0.0378 * cos(1.8 * phase));
	NORMAL = normalize(vec3(-side * slope, 0.0, 0.56));
}

void fragment() {
	vec2 p = vec2(span, UV.y);
	float border = min(min(p.x, 1.0 - p.x), min(p.y, 1.0 - p.y));
	vec2 d = abs(p - vec2(0.49, 0.50));
	float star = 1.0 - smoothstep(0.58, 0.61, sqrt(d.x) + sqrt(0.72 * d.y));
	float slash = 1.0 - smoothstep(0.16, 0.18, abs(p.x - p.y));
	vec3 color = mix(dye.rgb, white.rgb, side > 0.0 ? star : slash);
	color = mix(trim.rgb, color, smoothstep(0.022, 0.038, border));
	ALBEDO = color;
	EMISSION = 0.19 * color;
	ROUGHNESS = 0.84;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
