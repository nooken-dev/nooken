shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform sampler2D scenery : hint_screen_texture, filter_linear, repeat_disable;
uniform vec4 flash_color : source_color;
uniform vec4 core : source_color;
uniform float progress = 1.0;
uniform float flash = 0.0;

void vertex() {
	VERTEX += MODELVIEW_MATRIX[3].xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float wave = r - mix(0.08, 0.89, 1.0 - pow(1.0 - progress, 2.0));
	float ring = exp(-abs(wave) * 18.0) * (1.0 - progress);
	float fade = 1.0 - smoothstep(0.74, 1.0, r);
	vec2 offset = p * (1.0 / VIEWPORT_SIZE) * ring * 12.0 * sin(wave * 39.0);
	vec3 scene = texture(scenery, SCREEN_UV + offset).rgb;
	float corona = exp(-4.8 * r);
	float gleam = (exp(-47.0 * abs(p.y)) + 0.64 * exp(-65.0 * abs(p.x))) * exp(-1.7 * r);
	float bloom = (1.75 * corona + 0.64 * gleam) * flash;
	vec3 light = mix(flash_color.rgb, core.rgb, smoothstep(0.48, 1.2, bloom));
	ALBEDO = scene + light * (bloom * 1.73 + ring * 0.22);
	ALPHA = fade * clamp(2.32 * bloom + ring * 1.6, 0.0, 1.0);
}
