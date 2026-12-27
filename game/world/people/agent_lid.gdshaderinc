// The two eye patches occupy separate halves of the secondary UV channel.
vec3 agent_lid(vec3 base, vec2 eye_uv, vec3 skin, vec2 closure) {
	float side = step(0.5, eye_uv.x);
	float closed = mix(closure.x, closure.y, side);
	vec2 q = (eye_uv - vec2(0.25 + 0.5 * side, 0.5)) / vec2(0.11, 0.23);
	float footprint = 1.0 - smoothstep(0.83, 1.10, length(q * vec2(0.92, 0.97)));
	float seam = -0.34 + 0.40 * q.x * q.x;
	float edge = mix(1.16, seam, smoothstep(0.0, 0.92, closed));
	float cover = max(smoothstep(edge - 0.06, edge + 0.06, q.y),
		smoothstep(0.58, 0.98, closed));
	float line = (1.0 - smoothstep(0.016, 0.084, abs(q.y - edge)))
		* (1.0 - smoothstep(0.55, 0.82, abs(q.x))) * smoothstep(0.22, 0.81, closed);
	vec3 lid = mix(skin, skin * 0.23, line * 0.87);
	return mix(base, lid, footprint * max(cover, line));
}
