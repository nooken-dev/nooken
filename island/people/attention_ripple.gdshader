shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform sampler2D scenery : hint_screen_texture, filter_linear, repeat_disable;
uniform vec4 flash_color : source_color;
uniform float progress = 1.0;
uniform float flash = 0.0;
uniform float outward = 1.0;
varying vec2 center_uv;

void vertex() {
	vec4 origin = MODELVIEW_MATRIX[3];
	vec4 projected = PROJECTION_MATRIX * origin;
	center_uv = 0.5 + 0.5 * projected.xy / projected.w;
	VERTEX += origin.xyz;
}

void fragment() {
	vec2 from_center = UV * 2.0 - 1.0;
	float radius = length(from_center);
	float front = mix(0.13, 0.86, progress);
	float roughness = 0.045 * sin(19.0 * from_center.x + 9.0 * from_center.y)
		+ 0.027 * cos(13.0 * from_center.y - 8.0 * from_center.x);
	float wave = radius - front + roughness;
	float rim = 1.0 - smoothstep(0.0, 0.19, abs(wave));
	float air = (1.0 - smoothstep(0.79, 1.0, radius)) * smoothstep(-0.44, -0.07, from_center.x * outward);
	float fade = (1.0 - smoothstep(0.27, 1.0, progress)) * air;
	vec2 offset = (SCREEN_UV - center_uv) * (0.46 * fade * rim * sin(wave * 26.0));
	vec3 displaced = texture(scenery, SCREEN_UV + offset).rgb;
	displaced.r = texture(scenery, SCREEN_UV + offset * 1.22).r;
	displaced.b = texture(scenery, SCREEN_UV + offset * 0.78).b;
	float bloom = flash * air * (1.0 - smoothstep(0.065, 0.66, radius));
	ALBEDO = mix(displaced, flash_color.rgb, bloom * 0.78);
	ALPHA = max(bloom, rim * fade);
}
