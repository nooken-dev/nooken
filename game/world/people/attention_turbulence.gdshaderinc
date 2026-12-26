// Shared coordinates keep the singed edge and the base of the fire together.
float grain(ivec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.11369, 0.13787));
	q += dot(q, q.yzx + 19.19);
	return fract((q.x + q.y) * q.z);
}

float noise_at(vec2 p) {
	ivec2 cell = ivec2(floor(p));
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(grain(cell), grain(cell + ivec2(1,0)), f.x),
		mix(grain(cell + ivec2(0,1)), grain(cell + ivec2(1,1)), f.x), f.y);
}

float turbulence(vec2 p) {
	mat2 turn = mat2(vec2(1.61, 1.23), vec2(-1.23, 1.61));
	float mass = 0.56 * noise_at(p);
	p = turn * p + vec2(2.1, 0.8);
	mass += 0.28 * noise_at(p);
	return mass + 0.16 * noise_at(turn * p);
}
