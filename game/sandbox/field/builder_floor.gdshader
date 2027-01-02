shader_type spatial;
render_mode world_vertex_coords, ambient_light_disabled, specular_disabled, cull_back;

#include "res://sandbox/field/lighting.gdshaderinc"

uniform float spacing = .25;
varying vec2 world_xz;

void vertex() {
	world_xz = VERTEX.xz;
}

// World-locked like the island plan. Keep the strokes fine at close zoom,
// and fade each family of parallel lines before it becomes too dense.
float guide(vec2 point, vec2 pixel, float pitch, float weight) {
	vec2 distance_px = periodic_distance(point, pitch) / pixel;
	vec2 stroke = 1. - smoothstep(vec2(weight - .55), vec2(weight + .55), distance_px);
	stroke *= 1. - smoothstep(vec2(pitch * .07), vec2(pitch * .21), pixel);
	return max(stroke.x, stroke.y);
}

void fragment() {
	vec2 dx = dFdx(world_xz);
	vec2 dy = dFdy(world_xz);
	vec2 pixel = max(sqrt(dx * dx + dy * dy), vec2(.00001));
	float focus = focus_width(-VERTEX.z);
	float fine = guide(world_xz, pixel * focus, spacing, .55);
	float bold = guide(world_xz, pixel * focus, 2., .86);
	float key = studio_light(world_xz);
	vec3 paper = dusk ? mix(vec3(.105, .169, .215), vec3(.22, .327, .37), key)
		: mix(vec3(.77, .87, .88), vec3(.90, .95, .93), key);
	vec3 ink = dusk ? vec3(.80, .97, .96) : vec3(.18, .415, .525);
	vec3 color = mix(paper, ink, max(.20 * fine, .45 * bold) / focus);

	// Keep the full stroke inside the placement boundary, including at overview.
	vec2 inset = (ground_half_size - abs(world_xz)) / pixel;
	float rim = 1. - smoothstep(1.5, 2.5, min(inset.x, inset.y));
	color = mix(color, dusk ? vec3(1., .78, .39) : vec3(.88, .52, .10), rim);
	ALBEDO = shade_floor(color, world_xz, max(pixel.x, pixel.y) * focus);
}
