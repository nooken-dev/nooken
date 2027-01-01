shader_type spatial;
render_mode unshaded, fog_disabled;

// Pigment pairs in sRGB, in the order of Shell.Paint. UV carries paint and
// contact shading, keeping embroidery and fasteners on the garment surface.
const vec3 DAY[] = {
	vec3(255., 180., 15.), vec3(216., 126., 30.), vec3(49., 38., 56.),
	vec3(83., 73., 100.), vec3(31., 27., 44.), vec3(65., 232., 204.),
	vec3(255., 247., 224.), vec3(255., 137., 22.), vec3(255., 188., 39.),
	vec3(248., 68., 46.), vec3(255., 218., 188.), vec3(132., 61., 44.),
	vec3(72., 55., 83.)
};
const vec3 SHADE[] = {
	vec3(189., 92., 11.), vec3(137., 62., 20.), vec3(25., 19., 34.),
	vec3(42., 34., 59.), vec3(16., 13., 26.), vec3(10., 137., 144.),
	vec3(217., 183., 172.), vec3(188., 69., 14.), vec3(226., 108., 20.),
	vec3(167., 32., 43.), vec3(242., 162., 133.), vec3(74., 32., 36.),
	vec3(38., 27., 49.)
};

varying flat vec3 lit;
varying flat vec3 shade;
varying flat int paint;

void vertex() {
	paint = int(round(UV.x));
	lit = DAY[paint] / 255.;
	shade = SHADE[paint] / 255.;
}

float band(float x, float threshold, float softness) {
	float w = max(softness, fwidth(x) * .55);
	return smoothstep(threshold - w, threshold + w, x);
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	vec3 sun = normalize((VIEW_MATRIX * vec4(-4., 7., 4., 0.)).xyz);
	vec3 l = normalize(sun + vec3(-.44, .85, -.16));
	float contact = 1. - UV.y;
	float light = dot(n, l) - .85 * contact;
	float edge = 1. - max(0., dot(n, v));
	float shine = dot(n, normalize(l + v));
	float highlight = band(shine, .982, .004);
	float sheen = band(shine, .924, .021);
	bool soft = paint >= 8;
	vec3 color = mix(shade, lit, band(light, soft ? .05 : .24, .043));
	color *= 1. - (soft ? .12 : .30) * (1. - band(light, -.18, .035));
	color += (lit - shade) * (.20 * light);
	float polish = paint == 2 || paint == 3 || soft ? .16 : 1.;
	float glint = polish * (.22 * sheen + .68 * highlight);
	color = mix(color, vec3(1., .995, .92), glint * UV.y);
	color += vec3(.19, .105, .02) * band(edge, .62, .07) * polish;
	color += vec3(.075, .035, .0) * band(-n.y, .62, .045) * polish;
	color *= 1. - .4 * contact;
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(max((color + .055) / 1.055, vec3(0.)), vec3(2.4));
}
