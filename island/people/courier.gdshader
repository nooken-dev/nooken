shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// These are the embedded paintings in Courier.blend. Keep them in sRGB.
// The per-corner colors in the glTF are already linear.
uniform sampler2D portrait : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D iris_left : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D iris_right : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 dyes[8];

varying flat int finish;
varying vec3 tint;
varying vec3 point;

void vertex() {
	int slot = int(UV2.x * 16.0);
	tint = dyes[clamp(slot, 0, 7)];
	finish = int((1.0 - UV2.y) * 16.0);
	point = VERTEX;
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 dye = tint;
	float rough = .64;
	float spec = .32;
	if (finish == 1) {
		base = texture(portrait, UV).rgb;
		// Preserve the whites, highlights and the dark painted brows.
		float skin = smoothstep(.03, .29, base.r - base.b) * smoothstep(.06, .25, base.r);
		dye = mix(vec3(1.0), tint, skin);
	} else if (finish == 2 || finish == 3) {
		base = finish == 2 ? texture(iris_left, UV).rgb : texture(iris_right, UV).rgb;
		spec = .5;
		rough = .24;
	} else if (finish == 4) {
		METALLIC = .48;
		rough = .31;
	} else if (finish == 5) {
		vec3 p = point * 260.0;
		float resolved = 1.0 - smoothstep(.35, 1., length(fwidth(p)));
		float thread = sin(p.x + p.y) * sin(p.y + p.z);
		base *= 1. + .08 * resolved * thread;
		rough = .8;
	} else if (finish == 6) {
		rough = .49;
	}
	ALBEDO = base * dye;
	SPECULAR = spec;
	ROUGHNESS = rough;
	EMISSION = ALBEDO * .06;
}
