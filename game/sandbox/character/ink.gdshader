shader_type spatial;
render_mode cull_front, unshaded, fog_disabled, shadows_disabled;

void vertex() {
	// Keep a hairline at walking distance, cap its width on distant details.
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.);
	float pixel = 2. * clip.w / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	VERTEX += NORMAL * clamp(pixel * 1.12, .0028, .008);
}

void fragment() {
	vec3 ink = UV.x == 2. || UV.x == 3. || UV.x == 4.
		? vec3(.075, .052, .068)
		: vec3(.19, .085, .025);
	ALBEDO = OUTPUT_IS_SRGB ? ink : pow((ink + .055) / 1.055, vec3(2.4));
}
