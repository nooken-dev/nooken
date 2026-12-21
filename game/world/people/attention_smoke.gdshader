shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://world/people/attention_turbulence.gdshaderinc"

uniform vec4 soot : source_color;
uniform vec4 silver : source_color;
uniform vec4 ember : source_color;
uniform float age;
uniform float heat;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	// Advect the column upwards. The bottom clears first when the fuel runs out.
	float h = 1.0 - UV.y;
	float t = age * 1.32;
	vec2 p = vec2(UV.x * 3.2, h * 3.66 - t * 2.2);
	vec2 eddy = vec2(turbulence(p + vec2(0.18 * t, 6.1)), turbulence(p + vec2(5.2, 0.0))) - 0.5;
	p += (0.72 + h * 1.51) * eddy;
	float billow = turbulence(p + vec2(t * 0.27, -t * 0.6));
	float fold = turbulence(p * 2.72);
	float center = 0.46 + h * 0.18 + 0.069 * sin(h * 8.4 - t * 1.8) + eddy.x * 0.28;
	float width = 0.102 + 0.25 * h;
	float spread = (UV.x - center) / width;
	float density = 0.75 * billow + 0.25 * fold - 0.26 * spread * spread;
	float edge = smoothstep(0.17, 0.59, density);
	float top = 1.0 - smoothstep(0.58, 0.98, h + eddy.y * 0.22);
	float wake = h - age * 0.89 + eddy.y * 0.27;
	float plume = top * smoothstep(0.0, 0.20, h) * (1.0 - smoothstep(-0.12, 0.14, wake))
		* smoothstep(-1.56, -1.08, wake);
	float light = 0.52 * fold + 0.48 * billow + 0.28 * h + 0.18 * spread;
	vec3 ash = mix(soot.rgb, silver.rgb, smoothstep(0.36, 1.03, light));
	ALBEDO = mix(ash, ember.rgb, heat * (1.0 - smoothstep(0.04, 0.58, h)) * 0.66);
	ALPHA = 0.86 * plume * edge;
}
