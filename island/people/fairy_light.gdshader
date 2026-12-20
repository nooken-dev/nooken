shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 gold : source_color;
uniform vec4 cream : source_color;
uniform float strength = 1.0;
uniform bool star = false;

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float r = length(p);
	float halo = exp(-5.8 * r * r);
	float rays = pow(max(0.0, 1.0 - r), 1.8) * exp(-p.x * p.y * 24.0);
	float pin = 1.0 - smoothstep(0.54, 0.84, sqrt(p.x) + sqrt(0.70 * p.y));
	float light = star ? 0.47 * halo + 1.92 * pin + 1.67 * rays : 0.6 * halo + 0.4 * rays;
	ALBEDO = mix(gold.rgb, cream.rgb, clamp(pin + 0.40 * halo, 0.0, 1.0));
	ALPHA = strength * light;
}
