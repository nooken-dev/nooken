shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The portrait is an sRGB painting. Eye pigments and the outfit use linear
// vertex colours. Only the head changes closure on this shared material.
uniform sampler2D portrait : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 dyes[8];
instance uniform vec2 lids = vec2(0.0);

varying flat int finish;
varying vec3 tint;
varying vec3 cornea;

void vertex() {
	int slot = int(UV2.x * 16.0);
	tint = dyes[clamp(slot, 0, 7)];
	finish = int((1.0 - UV2.y) * 16.0);
	if (finish == 2 || finish == 3) {
		// One continuous optical surface over the recessed iris and pupil.
		vec2 arc = (UV - .5) * vec2(2.38, -2.13);
		cornea = MODELVIEW_NORMAL_MATRIX * vec3(arc, 1.);
	}
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 dye = tint;
	float rough = .86;
	float spec = .16;
	vec3 light = vec3(0.);
	if (finish == 1) {
		base = texture(portrait, UV).rgb;
		float skin = smoothstep(.03, .29, base.r - base.b) * smoothstep(.06, .25, base.r);
		dye = mix(vec3(1.0), tint, skin);
	} else if (finish == 2 || finish == 3) {
		float closed = finish == 2 ? lids.x : lids.y;
		vec3 surface = normalize(cornea);
		vec3 bounce = reflect(-VIEW, surface);
		// A broad sky reflection and a small, camera-relative softbox. Filter
		// its edge so that the glint survives at walking distance.
		vec3 world = mat3(INV_VIEW_MATRIX) * bounce;
		float sky = smoothstep(.16, .88, world.y);
		float rim = 1. - clamp(dot(VIEW, surface), 0., 1.);
		float spot = length(bounce - normalize(vec3(-.42, .60, .83)));
		float edge = clamp(.7 * fwidth(spot), .025, .25);
		float glint = 1. - smoothstep(.185 - edge, .185 + edge, spot);
		float iris = 1. - smoothstep(.194, .257, length((UV - .5) * vec2(1., .91)));
		base *= 1. - .17 * smoothstep(.55, .95, closed);
		light = vec3(.041, .042, .045) * sky + vec3(.037, .063, .084) * rim * rim;
		light += vec3(.98, .96, .94) * glint * (.22 + .78 * iris);
		light *= 1. - smoothstep(.89, 1., closed);
		NORMAL = surface;
		spec = .27;
		rough = .34;
	}
	ALBEDO = base * dye;
	SPECULAR = spec;
	ROUGHNESS = rough;
	EMISSION = ALBEDO * .06 + light;
}
