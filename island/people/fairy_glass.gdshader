shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

uniform vec4 glass : source_color;
uniform vec4 mint : source_color;
uniform vec4 ink : source_color;
uniform vec4 cream : source_color;
uniform float light_inside;
varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	// Broad teal refraction at the edge, clear through the center. A narrow
	// dark outer rim keeps the silhouette readable against water and sky.
	vec3 n = normalize(NORMAL);
	float facing = max(0.0, dot(n, normalize(VIEW)));
	float rim = 1.0 - smoothstep(0.12, 0.83, facing);
	float foot = 1.0 - smoothstep(-0.16, -0.09, height);
	float shoulder = smoothstep(0.08, 0.15, height);
	vec2 shine = (n.xy - vec2(-0.52, 0.42)) * vec2(8.0, 3.9);
	float highlight = 1.0 - smoothstep(0.54, 1.08, length(shine));
	highlight += 1.0 - smoothstep(0.04, 0.10, length(n.xy - vec2(-0.28, 0.59)));
	highlight += 0.72 * (1.0 - smoothstep(0.02, 0.13, length(n.xy - vec2(0.67, -0.29))));
	vec3 glaze = mix(glass.rgb, mint.rgb, clamp(0.18 + rim + foot * 0.55, 0.0, 1.0));
	glaze = mix(glaze, ink.rgb, 1.0 - smoothstep(0.04, 0.32, facing));
	glaze += light_inside * cream.rgb * (0.26 + 0.22 * rim);
	ALBEDO = mix(glaze, 1.65 * cream.rgb, clamp(highlight, 0.0, 1.0));
	ALPHA = clamp(0.22 + rim * 0.74 + highlight + 0.42 * foot + 0.24 * shoulder, 0.0, 1.0);
}
