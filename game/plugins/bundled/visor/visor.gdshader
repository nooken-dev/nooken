shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

void fragment() {
	// One opaque pass. The tinted glass catches a broad moving sky reflection
	// even in a room with no reflection probe. Colors here are linear.
	vec3 color = vec3(.88, .828, .71);
	float rough = .35;
	float metal = .21;
	vec3 glow = vec3(0.);
	if (UV2.x < .5) {
		vec3 n = normalize(NORMAL);
		float edge = 1. - clamp(dot(n, VIEW), .0, 1.);
		// Surface follows the lens, with the origin at the bridge.
		float x = (UV.x - .5) * 2.;
		float y = (UV.y - .532) * 2.5;
		float slope = y + .9 * n.y - .27 * n.x + .2 * cos(x * 4.);
		float shine = smoothstep(.10, .36, slope) * (1. - smoothstep(.5, 1.1, slope));
		// Integrate the thin glint as the wearer recedes from the camera.
		float width = max(.045, fwidth(slope));
		float glint = (.045 / width) * (1. - smoothstep(.01, width, abs(slope - .38)));
		glint *= 1. - smoothstep(.64, .83, abs(x));
		float rim = edge * edge;
		color = mix(vec3(.011, .012, .035), vec3(.022, .063, .096), smoothstep(-.55, .9, y));
		glow = vec3(.025, .061, .119) * shine + rim * vec3(.10, .34, .44);
		glow += vec3(.29, .56, .58) * glint * smoothstep(.25, .57, abs(x));
		glow += vec3(.042, .031, .097) * (1. - smoothstep(-.8, -.36, y));
		rough = .2;
		metal = .34;
	} else if (UV2.x < 1.5) {
		color = vec3(.012, .027, .041);
		rough = .66;
		metal = .0;
	} else if (UV2.x > 2.5 && UV2.x < 3.5) {
		// Distance along the binding keeps the ribs even through the bends.
		float thread = 89. * TAU * UV.x;
		float rib = cos(thread) * (1. - smoothstep(.7, 3., fwidth(thread)));
		color = vec3(.049, .33, .31) * (1. + .24 * rib);
		rough = .83;
		metal = .0;
	} else if (UV2.x > 3.5 && UV2.x < 4.5) {
		color = vec3(.95, .49, .092);
		metal = .6;
	} else if (UV2.x > 4.5) {
		color = vec3(.14, .85, .64);
		glow = color * .22;
	}
	ALBEDO = color * UV2.y;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = color * .025 + glow;
}
