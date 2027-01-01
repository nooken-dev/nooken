shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

// Three overlapping bends carry the tips a little farther than the knot.
// The normal and the strand axis follow the same arc as the silhouette.
uniform mat3 knot;
uniform mat3 fall;
uniform mat3 flick;
varying vec3 fiber;

void vertex() {
	vec3 axis = TANGENT;
	if (UV2.y > 0.) {
		float t = UV2.y;
		mat3 a = mat3(1.) + (knot - mat3(1.)) * smoothstep(0., .19, t);
		mat3 b = mat3(1.) + (fall - mat3(1.)) * smoothstep(.18, .42, t);
		mat3 c = mat3(1.) + (flick - mat3(1.)) * smoothstep(.44, .74, t);
		vec3 top = vec3(.018, .151, -.162);
		vec3 arc = vec3(.105, .172, -.304);
		vec3 tip = vec3(.164, -.035, -.377);
		VERTEX = tip + c * (VERTEX - tip);
		VERTEX = arc + b * (VERTEX - arc);
		VERTEX = top + a * (VERTEX - top);
		mat3 sweep = a * b * c;
		NORMAL = normalize(sweep * NORMAL);
		axis = sweep * axis;
	}
	fiber = (MODELVIEW_MATRIX * vec4(axis, 0.)).xyz;
}

float edge(float x, float at, float width) {
	float step_width = max(width, fwidth(x) * .6);
	return smoothstep(at - step_width, at + step_width, x);
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	vec3 sun = normalize((VIEW_MATRIX * vec4(-4., 7., 4., 0.)).xyz);
	vec3 light = normalize(sun + vec3(-.39, .74, .13));
	float facing = max(dot(v, n), 0.);
	float bright = dot(n, light);
	float side = UV2.x;
	float tip = UV.y;
	vec3 color;
	if (UV.x > 1.5) {
		color = mix(vec3(.86, .32, .025), vec3(1., .72, .08), edge(bright, .12, .08));
		color += vec3(.04, .15, .33) * edge(bright, .81, .04);
		color *= mix(.63, 1., edge(facing, .14, .025));
	} else {
		vec3 dark = vec3(.125, .061, .135);
		vec3 plum = vec3(.258, .121, .202);
		vec3 chestnut = vec3(.43, .208, .202);
		color = mix(dark, plum, edge(bright, -.16, .062));
		color = mix(color, chestnut, edge(bright, .45, .058));
		color *= UV.x * (.94 + bright * .15);
		color += vec3(.112, .027, .004) * smoothstep(.57, 1., tip);
		// A broken band of sky catches the combed ridges of each lock.
		float cut = .06 * abs(side) - .078 * edge(side, -.16, .047);
		float angle = abs(dot(normalize(fiber), normalize(light + v)) + cut);
		float shine = (1. - edge(angle, .158, .045)) * smoothstep(-.06, .64, bright);
		float glint = (1. - edge(angle, .048, .007)) * edge(side, -.76, .06);
		color += shine * (vec3(.224, .138, .121) + vec3(.265, .182, .105) * glint);
		// A second warm reflection traces the curve of the long locks.
		if (UV2.y > 0.) {
			float bend = tip + .055 * side + (UV.x - 1.) * .14;
			float gloss = 1. - edge(abs(bend - .54), .043, .022);
			float streak = 1. - edge(abs(side - .55 + .28 * tip), .069, .04);
			color += vec3(.115, .047, .036) * gloss * smoothstep(-.32, .4, bright);
			color += vec3(.128, .067, .053) * streak * smoothstep(-.12, .5, bright);
		}
		color += vec3(.172, .064, .02) * edge(1. - facing, .67, .06) * max(0., bright);
		color = mix(vec3(.085, .036, .093), color, edge(facing, .17, .03));
	}
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(max((color + .055) / 1.055, vec3(0.)), vec3(2.4));
}
