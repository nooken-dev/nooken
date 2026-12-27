shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D iris_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform vec2 gaze = vec2(0.0);
instance uniform vec2 blink = vec2(0.0);

void fragment() {
	// Each eye has its own half of the atlas. Leave its lid edge fixed.
	vec2 cell = vec2(fract(UV.x * 2.0), UV.y);
	float edge = (cell.x - .5) / .44;
	float arc = max(0.0, 1.0 - edge * edge);
	float shut = .5 + mix(.081, -.074, blink.y) * arc;
	float top = mix(0.0, shut, blink.x);
	float bottom = mix(1.0, shut, blink.x * blink.x);
	if (cell.y < top || cell.y > bottom || blink.x >= .993) {
		discard;
	}
	float travel = 1.0 - smoothstep(.16, .37, length(cell - vec2(.5)));
	ALBEDO = texture(iris_map, UV - travel * gaze * vec2(.043, -.086)).rgb;
	ROUGHNESS = .47;
	SPECULAR = .22;
	EMISSION = ALBEDO * .07;
}
