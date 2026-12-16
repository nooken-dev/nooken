// Main boughs and their sprays follow the same wave. Only the second
// term is local to a spray and falls to zero at its attachment.
vec3 breeze(vec3 local, vec3 world, float flutter, float t) {
	float height = smoothstep(1.6, 6.4, local.y);
	float gust = sin(world.x * 0.48 + world.z * 0.21 + t * 1.54);
	float twist = sin(world.z * 0.86 - world.y * 0.52 + t * 2.17);
	float flicker = sin(7.4 * t + dot(world, vec3(2.8, 2.13, 4.7)));
	return vec3(0.048 * gust, 0.01 * twist, 0.024 * twist) * height
			+ vec3(0.025 * twist, 0.022 * flicker, 0.012 * gust) * flutter;
}
