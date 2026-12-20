shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec4 mint : source_color;
uniform vec4 iris : source_color;
uniform vec4 cream : source_color;
uniform vec4 glass : source_color;

void fragment() {
	// Both pairs of wings hinge at the narrow end. Branches and the rim
	// follow the local width of the membrane as it tapers to the hinge.
	float u = clamp(UV.x, 0.001, 0.999);
	float v = UV.y - 0.5 + 0.085 * sin(3.14159 * u);
	float width = sqrt(u * (1.0 - u)) * (0.38 + 0.85 * u);
	float edge = width - abs(v);
	float aa = max(fwidth(edge), 0.005);
	if (edge < -aa) { discard; }
	float rib = abs(v - 0.042 * sin(6.28 * u));
	float vein = min(abs(u - 0.39 - 0.85 * abs(v)), abs(u - 0.62 - 0.63 * abs(v)));
	float lace = 1.0 - smoothstep(0.008, 0.021 + aa, min(vein, rib));
	float dot_edge = length(vec2(u - 0.79, abs(v) - 0.18));
	lace = max(lace, 1.0 - smoothstep(0.038, 0.055 + aa, dot_edge));
	float border = 1.0 - smoothstep(0.024, 0.042 + aa, edge);
	float sheen = 0.5 + 0.5 * sin(4.4 * u - 2.0 * v + 3.0 * NORMAL.z);
	vec3 opal = mix(mint.rgb, iris.rgb, sheen * 0.83);
	vec3 membrane = mix(opal * 0.91, cream.rgb * 1.19, lace * 0.89);
	ALBEDO = mix(membrane, mix(iris.rgb, glass.rgb, u), border);
	ALPHA = smoothstep(-aa, aa, edge) * min(1.0, 0.81 + 0.16 * lace + 0.29 * border);
}
