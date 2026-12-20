shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 outer : source_color;
uniform vec4 core : source_color;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * length(MODEL_MATRIX[1].xyz), 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz, 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	float height = 1.0 - UV.y;
	float lean = 0.19 * sin(height * 9.0 + TIME * 12.0) * height;
	float x = abs(2.0 * UV.x - 1.0 - lean);
	float width = sin(3.14159 * pow(height, 0.59)) * (0.75 - 0.19 * height);
	float edge = width - x;
	ALPHA = smoothstep(0.0, 0.21, edge);
	ALBEDO = mix(outer.rgb, core.rgb, smoothstep(0.05, 0.44, edge) * (1.0 - height)) * 1.45;
}
