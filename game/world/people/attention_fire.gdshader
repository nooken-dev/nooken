shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://world/people/attention_turbulence.gdshaderinc"

uniform vec4 outer : source_color;
uniform vec4 core : source_color;
uniform vec4 hot : source_color;
uniform float seed;

void vertex() {
	// Each flame rises from a point on the moving canopy. Keep its up
	// axis vertical while the worker tilts and recoils under the handle.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * length(MODEL_MATRIX[1].xyz), 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz, 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	float h = 1.0 - UV.y;
	float t = TIME * 2.1 + seed;
	vec2 flow = vec2(UV.x * 3.9 + seed, 2.7 * h - t);
	float curl = turbulence(flow * 0.74 + vec2(t * 0.15, 0.0)) - 0.5;
	flow.x += (0.24 + 2.0 * h) * curl;
	float fuel = turbulence(flow * 1.64 + vec2(0.0, -t * 0.67));
	float x = (UV.x - 0.5) * 2.0 + (0.15 + h * 1.31) * curl;
	float heat = 0.90 - h * 1.02 - x * x * 1.09 + (fuel - 0.5) * (0.68 + 1.35 * h);
	float soft = smoothstep(0.0, 0.14, h) * (1.0 - smoothstep(0.78, 1.0, h))
		* (1.0 - smoothstep(0.74, 1.0, abs(2.0 * UV.x - 1.0)));
	float fringe = 0.19 * smoothstep(-0.43, 0.08, heat);
	float plasma = smoothstep(0.07, 0.31, heat);
	vec3 color = mix(outer.rgb, core.rgb, smoothstep(0.21, 0.65, heat));
	color = mix(color, hot.rgb, smoothstep(0.69, 1.02, heat));
	// Keep the amber midtones in both the sRGB and HDR renderers.
	ALBEDO = color * (1.0 + (OUTPUT_IS_SRGB ? 0.09 : 0.35) * plasma);
	ALPHA = soft * min(1.0, fringe + 0.83 * plasma);
}
