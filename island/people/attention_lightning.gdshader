shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform vec4 core : source_color;
uniform vec4 fringe : source_color;
uniform float intensity = 0.0;
uniform float tip_height = 8.0;
uniform float grounded = 0.0;
varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	float edge = abs(2.0 * UV.x - 1.0);
	float filament = 1.0 - smoothstep(0.14, 0.39, edge);
	float glow = 1.0 - smoothstep(0.15, 1.0, edge);
	float reached = smoothstep(tip_height - 0.032, tip_height + 0.028, height);
	float leader = 0.19 + 0.45 * exp(-max(0.0, height - tip_height) * 1.8);
	ALBEDO = mix(fringe.rgb, core.rgb, filament);
	ALPHA = intensity * reached * mix(leader, 1.0, grounded) * (0.52 * glow + 0.48 * filament);
}
