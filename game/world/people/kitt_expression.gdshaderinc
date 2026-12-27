// Both the game and the art gym use Kitt's painted portrait and eye projections.
// Hand the last lash-width of the blink from the eyeball to the closed lid.
const float KITT_LID_CONTACT = .974;
const float KITT_MOUTH_REGION = .64;

// Fade the baked smile crease beneath the rounded mouth in the portrait.
float kitt_purse(vec2 coord, vec2 lips, float coverage) {
	return coord.y > KITT_MOUTH_REGION ? lips.y * coverage : 0.;
}

vec4 portrait_frame(sampler2D atlas, vec2 coord, float pose, vec2 dx, vec2 dy) {
	vec2 at = (coord + vec2(floor(pose), 0.)) * vec2(.1, .5);
	vec4 a = textureGrad(atlas, at, dx, dy);
	vec4 b = textureGrad(atlas, at + vec2(.1, 0.), dx, dy);
	return mix(a, b, fract(pose));
}

vec4 kitt_portrait(sampler2D atlas, vec2 coord, vec3 lids, vec2 lips) {
	// Measure the projection before choosing a tile, even on the midline.
	vec2 dx = dFdx(coord) * vec2(.1, .5);
	vec2 dy = dFdy(coord) * vec2(.1, .5);
	float pose;
	float blend;
	float offset = 0.;
	if (coord.y > KITT_MOUTH_REGION) {
		// Keep the fine lip line at rest. Round it gradually as the lips purse.
		pose = mix(.032, 1., max(lips.x, lips.y));
		blend = smoothstep(.31, .69, lips.y / max(.001, lips.x + lips.y));
	} else {
		bool left_eye = coord.x < .5;
		if ((left_eye ? lids.x : lids.y) < KITT_LID_CONTACT) {
			return vec4(0.);
		}
		pose = 1.;
		blend = lids.z;
		// The two painted lashes share endpoints and are 22 texels apart
		// at their apex. Align their arcs before blending to keep one line.
		float edge = (coord.x - (left_eye ? .234 : .760)) / .133;
		offset = (22. / 384.) * max(0., 1. - edge * edge);
	}
	pose = clamp(pose, 0., 1.) * 9.;
	coord.y += offset * blend;
	if (blend <= 0.) {
		return portrait_frame(atlas, coord, pose, dx, dy);
	}
	vec4 raised = portrait_frame(atlas, coord + vec2(0., 1. - offset), pose, dx, dy);
	if (blend >= 1.) {
		return raised;
	}
	return mix(portrait_frame(atlas, coord, pose, dx, dy), raised, blend);
}

vec3 kitt_eye(sampler2D iris, vec2 uv, vec2 gaze, vec2 blink) {
	vec2 cell = vec2(fract(uv.x * 2.), uv.y);
	float side = step(.5, uv.x);
	// The outer corners stay in place while the upper lid leads the blink.
	float edge = (cell.x - mix(.486, .514, side)) / .412;
	float arc = max(0., 1. - edge * edge);
	float span = sqrt(arc);
	// Project the two closed lashes back onto the eye cages.
	float shut = mix(.534 + .081 * arc, .516 - .123 * arc, blink.y);
	float top = mix(.5 - .380 * span, shut, blink.x);
	float bottom = mix(.5 + .385 * span, shut, blink.x * blink.x);
	if (cell.y < top || cell.y > bottom || blink.x >= KITT_LID_CONTACT) {
		discard;
	}
	float travel = 1. - smoothstep(.16, .37, length(cell - vec2(.5)));
	vec2 aim = travel * gaze * vec2(.086, -.086);
	vec3 paint = texture(iris, uv - aim * vec2(.5, 1.)).rgb;
	// The highlights are painted into each iris, at different tile positions.
	vec2 glint = vec2(mix(.761, .507, side), .400);
	float shine = 1. - smoothstep(.027, .050, distance(cell - aim, glint));
	paint = mix(paint, vec3(.97, .84, .69), .86 * shine);
	float open_eye = smoothstep(.012, .035, cell.y - top);
	open_eye *= 1. - smoothstep(.91, KITT_LID_CONTACT, blink.x);
	return mix(vec3(.071, .023, .012), paint, open_eye);
}
