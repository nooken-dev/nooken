shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform vec4 core : source_color;
uniform vec4 fringe : source_color;
uniform vec4 corona : source_color;
uniform float intensity = 0.0;
uniform float tip_height = 8.0;
uniform float grounded = 0.0;
varying float height;

void vertex() {
	// Both edges of the ribbon carry the height of its centerline.
	height = UV2.x;
	float flicker = sin(height * 23.0 + TIME * 42.0) + 0.46 * sin(height * 68.0 - TIME * 31.0);
	VERTEX.x += flicker * 0.011 * smoothstep(0.0, 0.4, height);
}

void fragment() {
	float r = abs(2.0 * UV.x - 1.0);
	float width = max(0.047, 0.56 * fwidth(UV.x));
	float wire = 1.0 - smoothstep(width * 0.42, width * 1.84, r);
	float inner = exp(-r * 9.0);
	float halo = exp(-r * 3.6) * (1.0 - smoothstep(0.64, 1.0, r));
	float reached = smoothstep(tip_height - 0.08, tip_height + 0.03, height);
	float leader = 0.21 + 0.55 * exp(-max(0.0, height - tip_height) * 2.1);
	float power = intensity * reached * mix(leader, 1.0, grounded) * UV.y;
	vec3 charge = mix(corona.rgb, fringe.rgb, smoothstep(0.04, 0.65, inner));
	ALBEDO = mix(charge * (1.0 + inner), core.rgb * 2.2, wire);
	ALPHA = power * min(1.0, wire + 0.76 * inner + 0.56 * halo);
}
