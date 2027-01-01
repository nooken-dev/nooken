shader_type spatial;
render_mode world_vertex_coords, ambient_light_disabled, specular_disabled, cull_back;

uniform bool grid_mode = false;
#include "res://sandbox/field/lighting.gdshaderinc"

const float PANEL_PITCH = 3.45;
const float GRID_STEP = PANEL_PITCH / 3.0;
const float DOT_STEP = GRID_STEP / 5.0;

varying vec2 world_xz;

void vertex() {
	world_xz = VERTEX.xz;
}

vec3 panels(vec2 point, float pixel, vec3 base) {
	float detail = 1.0 - smoothstep(.090, .47, pixel);
	if (detail < .001) return base;

	vec2 cell = point / PANEL_PITCH;
	vec2 offset = (fract(cell) - .5) * PANEL_PITCH;
	float half_side = PANEL_PITCH * .5 - .010;
	float edge = rounded_box(offset, vec2(half_side), .115);
	float aa = max(pixel * .47, .001);
	float surface = 1.0 - smoothstep(-aa, aa, edge);
	float bevel = surface * smoothstep(-.040 - aa, -.003 + aa, edge);
	vec2 wall = max(abs(offset) - (half_side - .115), vec2(.0001)) * sign(offset);
	float edge_light = dot(wall / max(length(wall), .0001), KEY_AXIS);

	float batch = tile_variation(floor(cell)) - .5;
	vec3 slab = base + batch * (dusk ? vec3(.048, .042, .041) : vec3(.046, .039, .043));
	float fine = 1.0 - smoothstep(.008, .023, pixel);
	if (fine > .001) slab += (tile_variation(floor(point * 58.0)) - .5) * (dusk ? .037 : .023) * fine;
	vec3 grout = base * (dusk ? .57 : .84);
	vec3 color = mix(grout, slab + bevel * ((dusk ? .032 : .009) + .065 * edge_light), surface);

	// The recessed alignment pin sits in the small space between four corners.
	float pin = length(abs(fract(cell + .5) - .5) * PANEL_PITCH);
	float collar = 1.0 - smoothstep(.036 - aa, .036 + aa, pin);
	float center = 1.0 - smoothstep(.021 - aa, .021 + aa, pin);
	float hardware = 1.0 - smoothstep(.014, .075, pixel);
	color = mix(color, base + .038, collar * hardware * .66);
	color = mix(color, base * .52, center * hardware * .92);
	return mix(base, color, detail);
}

float grid_lines(vec2 point, vec2 pixel, float spacing, float radius) {
	vec2 coverage = line_coverage(periodic_distance(point, spacing), pixel, radius);
	coverage *= 1.0 - smoothstep(vec2(spacing * .16), vec2(spacing * .58), pixel);
	return max(coverage.x, coverage.y);
}

vec3 grid(vec2 point, vec2 pixel, vec3 base) {
	float major = grid_lines(point, pixel, PANEL_PITCH, .0085);
	float minor = grid_lines(point, pixel, GRID_STEP, .0055);
	float span = max(pixel.x, pixel.y);
	float small_detail = 1.0 - smoothstep(.018, .069, span);
	float marks = 0.0;
	if (small_detail > .001) {
		float aa = max(span * .48, .001);
		float dot_mark = 1.0 - smoothstep(.009 - aa, .009 + aa,
			length(periodic_distance(point, DOT_STEP)));
		float dots = dot_mark * min(1.0, .012 / aa);

		vec2 offset = periodic_distance(point, PANEL_PITCH);
		vec2 arm = line_coverage(offset, pixel, .015);
		vec2 cap = 1.0 - smoothstep(vec2(.086 - aa), vec2(.086 + aa), offset);
		float every_other = mod(dot(floor(point / PANEL_PITCH + .5), vec2(1.0)), 2.0);
		float cross_mark = max(arm.x * cap.y, arm.y * cap.x) * every_other;
		marks = max(.42 * dots, .77 * cross_mark) * small_detail;
	}
	float strokes = max(max(major * .55, minor * .23), marks);
	return mix(base, dusk ? vec3(.85, .704, .59) : vec3(1., .987, .97), strokes);
}

void fragment() {
	vec2 pixel = fwidth(world_xz) * focus_width(-VERTEX.z);
	float span = max(pixel.x, pixel.y);
	float key = studio_light(world_xz);
	vec3 base = dusk ? mix(vec3(.177, .167, .207), vec3(.61, .434, .363), key)
		: mix(vec3(.72, .712, .764), vec3(.936, .863, .818), key);
	if (grid_mode) base *= dusk ? vec3(.89, .90, .96) : vec3(.94, .951, .977);
	vec3 color = grid_mode ? grid(world_xz, pixel, base) : panels(world_xz, span, base);
	ALBEDO = floor_albedo(color, world_xz, span);
}
