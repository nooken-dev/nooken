shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
instance uniform vec4 strap : source_color = vec4(.09,.71,.62,1.);
instance uniform vec3 meters = vec3(-1.);

vec3 gauge(vec2 p, float radius, float value, vec3 ink, float aa) {
	float r = length(p);
	float band = 1. - smoothstep(.039, .068 + aa, abs(r - radius));
	float turn = fract(atan(p.x, p.y) / TAU + 1.);
	float progress = 1. - smoothstep(value - .012, value + .012, turn);
	return ink * band * mix(.105, 1., progress);
}

void fragment() {
	vec3 color = vec3(.88,.83,.68);
	float metal = .36;
	float rough = .34;
	vec3 light = vec3(0.);
	if (UV2.x < 1.5) {
		float y = UV.y * 90.;
		float weave = cos(y) * (1. - smoothstep(.55, 2.7, fwidth(y)));
		color = strap.rgb * (1. + .18 * weave);
		if (UV2.x > .5) { color = mix(strap.rgb,vec3(1.),.3); }
		rough = .81;
		metal = 0.;
	} else if (UV2.x < 2.5) {
		color = vec3(.93,.90,.72);
	} else if (UV2.x < 3.5) {
		color = vec3(.99,.48,.083);
		metal = .63;
	} else if (UV2.x < 4.5) {
		color = vec3(.009,.043,.056);
	} else {
		float aa = min(.1, max(fwidth(UV.x), fwidth(UV.y)) * .52);
		float rim = 1. - clamp(dot(normalize(NORMAL),VIEW),0.,1.);
		float stripe = UV.y + .48 * UV.x + NORMAL.y * .77;
		float glint = 1. - smoothstep(.0,.14,abs(stripe - .51));
		color = vec3(.008,.023,.032);
		rough = .205;
		metal = .18;
		light = vec3(.063,.12,.155) * glint + vec3(.054,.22,.21) * rim * rim;
		light += gauge(UV,.61,meters.x,vec3(1.,.24,.112),aa);
		light += gauge(UV,.436,meters.y,vec3(.052,.91,.62),aa);
		light += gauge(UV,.26,meters.z,vec3(1.,.69,.107),aa);
	}
	ALBEDO = color * UV2.y;
	METALLIC = metal;
	ROUGHNESS = rough;
	EMISSION = light;
}
