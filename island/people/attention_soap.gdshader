shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha, shadows_disabled;

uniform vec4 foam : source_color;
uniform vec4 sky : source_color;
uniform vec4 rose : source_color;
uniform vec4 iris : source_color;
uniform vec4 ink : source_color;
uniform float seed;
uniform float burst;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y += 0.035 * sin(5.0 * TIME + seed) * p.x;
	float r = length(p);
	float angle = atan(p.y, p.x);
	float edge = max(0.025, fwidth(r));
	float radius = 0.552 + 0.065 * burst;
	float film = 0.5 + 0.5 * sin(3.4 * angle + r * 6.8 + seed + TIME * 2.3);
	vec3 tint = mix(rose.rgb, sky.rgb, film);
	tint = mix(tint, iris.rgb, 0.38 * (1.0 + sin(angle + TIME)));
	float band = smoothstep(0.21, 0.48, r);
	float rim = 1.0 - smoothstep(0.018, 0.049 + edge, abs(r - radius + 0.05));
	float spot = 1.0 - smoothstep(0.075, 0.11 + edge, length(p - vec2(-0.18, -0.23)));
	float spark = 1.0 - smoothstep(0.015, 0.042 + edge, length(p - vec2(0.21, 0.28)));
	vec3 shell = mix(tint, foam.rgb, max(max(spot, spark), rim * 0.85));
	shell = mix(shell, ink.rgb, 0.78 * smoothstep(radius - 0.037, radius + edge * 0.5, r));
	float body = (1.0 - smoothstep(radius, radius + edge, r)) * (1.0 - smoothstep(0.0, 0.28, burst));
	float spray = smoothstep(0.62, 0.97, cos(6.0 * angle + seed)) * (1.0 - smoothstep(0.018, 0.127, abs(r - 0.48 - 0.39 * burst)));
	spray *= smoothstep(0.0, 0.16, burst) * (1.0 - burst);
	ALBEDO = mix(shell * 1.25, 1.62 * foam.rgb, spray);
	ALPHA = max(spray, body * min(1.0, 0.38 + 0.79 * band + spot + spark));
}
