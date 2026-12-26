shader_type spatial;
render_mode unshaded, fog_disabled;

// GYM_VERTEX
uniform int gym_inspect_mode = 0;

// Integrate alternating squares over a pixel to keep the distant grid quiet.
float gym_stripe(float gym_at, float gym_width) {
	float gym_a = (gym_at - gym_width * .5) * .5;
	float gym_b = (gym_at + gym_width * .5) * .5;
	float gym_count = floor(gym_b) + min(fract(gym_b) * 2., 1.) - floor(gym_a) - min(fract(gym_a) * 2., 1.);
	return gym_count / gym_width;
}

vec3 gym_grid(vec2 gym_uv) {
	vec2 gym_dx = dFdx(gym_uv);
	vec2 gym_dy = dFdy(gym_uv);
	// A flat, neutral surface denotes missing UVs and packed material IDs.
	if (abs(gym_dx.x * gym_dy.y - gym_dx.y * gym_dy.x) < 1.e-12) {
		return vec3(.23, .24, .27);
	}
	vec2 gym_point = gym_uv * 12.;
	vec2 gym_pixel = max((abs(gym_dx) + abs(gym_dy)) * 12., vec2(.0001));
	float gym_u = gym_stripe(gym_point.x, gym_pixel.x);
	float gym_v = gym_stripe(gym_point.y, gym_pixel.y);
	vec3 gym_tile = mix(vec3(.078, .112, .158), vec3(.86, .86, .75), gym_u + gym_v - 2. * gym_u * gym_v);
	// Each large square starts with orange along +U and turquoise along +V.
	vec2 gym_cell = fract(gym_point / 3.);
	vec2 gym_aa = max(gym_pixel / 3., vec2(.001));
	vec2 gym_line = 1. - smoothstep(vec2(.024), vec2(.024) + gym_aa, gym_cell);
	vec2 gym_length = 1. - smoothstep(vec2(.27), vec2(.27) + gym_aa, gym_cell);
	float gym_weight = 1. - smoothstep(.06, .41, max(gym_pixel.x, gym_pixel.y));
	gym_tile = mix(gym_tile, vec3(1., .24, .028), gym_line.y * gym_length.x * gym_weight);
	return mix(gym_tile, vec3(.014, .74, .72), gym_line.x * gym_length.y * gym_weight);
}

void fragment() {
	vec3 gym_n = normalize(NORMAL);
	float gym_diffuse = max(0., dot(gym_n, normalize(vec3(-.43, .68, .61))));
	float gym_bounce = .16 * max(.0, dot(gym_n, normalize(vec3(.65, -.3, .41))));
	float gym_tone = .21 + .68 * gym_diffuse + gym_bounce;
	if (gym_inspect_mode == 0) {
		ALBEDO = vec3(.88, .654, .49) * gym_tone;
	} else if (gym_inspect_mode == 1) {
		ALBEDO = vec3(.038, .059, .102) * gym_tone;
	} else if (gym_inspect_mode == 2) {
		ALBEDO = gym_grid(UV) * (.67 + .33 * gym_tone);
	} else if (gym_inspect_mode == 3) {
		vec3 gym_direction = mat3(INV_VIEW_MATRIX) * gym_n;
		ALBEDO = pow(clamp(gym_direction * .5 + .5, vec3(.0), vec3(1.)), vec3(2.2));
	} else if (gym_inspect_mode == 4) {
		ALBEDO = vec3(.005, .008, .014);
	} else {
		ALBEDO = vec3(.13, .72, .83);
	}
}
