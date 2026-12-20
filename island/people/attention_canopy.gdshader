shader_type spatial;
render_mode cull_disabled;

uniform vec4 cloth : source_color;
uniform vec4 trim : source_color;
uniform vec4 ember : source_color;
uniform float burn;

void fragment() {
	float ragged_edge = UV.y + 0.07 * sin(UV.x * 32.0) + 0.05 * sin(UV.x * 17.0 + UV.y * 18.0);
	if (burn > 0.0 && ragged_edge < burn) { discard; }
	float singe = (1.0 - smoothstep(0.0, 0.11, ragged_edge - burn)) * step(0.001, burn);
	float band = max(smoothstep(0.83, 0.9, UV.y), 1.0 - smoothstep(0.0, 0.04, min(UV.x, 1.0 - UV.x)));
	ALBEDO = mix(mix(cloth.rgb, trim.rgb, band), vec3(0.035), singe * 0.84);
	EMISSION = ember.rgb * singe * singe * 2.2;
	ROUGHNESS = 0.83;
}
