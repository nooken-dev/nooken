shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// These are the embedded paintings in Courier.blend. Keep them in sRGB.
// The per-corner colors in the glTF are already linear.
uniform sampler2D portrait : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D iris_left : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D iris_right : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 dyes[8];
instance uniform float lid_closure = 0.0;

varying flat int finish;
varying vec3 tint;

void vertex() {
	int slot = int(UV2.x * 16.0);
	tint = dyes[clamp(slot, 0, 7)];
	finish = int((1.0 - UV2.y) * 16.0);
	if (finish == 2 || finish == 3) {
		// The blink morph closes the entire eye surface. Keep the painted
		// pupil round while the outer UVs stay anchored to the lashes.
		vec2 inner = clamp((vec2(.437, .429) - abs(UV - .5)) / vec2(.112, .106), 0.0, 1.0);
		UV.y = mix(UV.y, .475, .85 * lid_closure * inner.x * inner.y);
	}
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 dye = tint;
	// Broad matte colours keep the outfit readable at island scale.
	float rough = .86;
	float spec = .16;
	if (finish == 1) {
		base = texture(portrait, UV).rgb;
		// Preserve the whites, highlights and the dark painted brows.
		float skin = smoothstep(.03, .29, base.r - base.b) * smoothstep(.06, .25, base.r);
		dye = mix(vec3(1.0), tint, skin);
	} else if (finish == 2 || finish == 3) {
		base = finish == 2 ? texture(iris_left, UV).rgb : texture(iris_right, UV).rgb;
		spec = .29;
		rough = .36;
	}
	ALBEDO = base * dye;
	SPECULAR = spec;
	ROUGHNESS = rough;
	EMISSION = ALBEDO * .06;
}
