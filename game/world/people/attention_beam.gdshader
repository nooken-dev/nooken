shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 light_color : source_color;
uniform float brightness = 0.0;

void fragment() {
	// A tight white core, warm falloff and four tapered diffraction rays.
	// The quad stays on the lantern, so scenery still occludes the light.
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	float core = 1.0 - smoothstep(0.12, 0.24, radius);
	float halo = exp(-4.3 * radius) * (1.0 - smoothstep(0.57, 1.0, radius));
	vec2 axes = abs(p);
	float cross_ray = exp(-axes.y * 54.0) + 0.71 * exp(-axes.x * 68.0);
	float glint = cross_ray * (1.0 - smoothstep(0.1, 0.95, radius));
	ALBEDO = mix(light_color.rgb, vec3(1.0), core);
	ALPHA = brightness * min(1.0, core + 0.92 * halo + 0.92 * glint);
}
