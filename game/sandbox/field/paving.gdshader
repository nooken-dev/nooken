shader_type spatial;
render_mode world_vertex_coords, ambient_light_disabled, specular_disabled, cull_back;

#include "res://sandbox/field/lighting.gdshaderinc"

uniform sampler2D grain : repeat_enable, filter_linear_mipmap_anisotropic;
const float TILE = 1.24;
const vec2 PLATE = vec2(2.48, 1.68);

varying vec2 world_xz;

void vertex() {
	world_xz = VERTEX.xz;
}

float fill_edge(float distance_to_edge, float aa) {
	return 1. - smoothstep(-aa, aa, distance_to_edge);
}

vec3 porcelain(vec2 point, vec2 pixel, vec3 texture_grain, vec3 eye) {
	// Square-cut tiles, with a hairline of graphite and a glint on the lip.
	vec2 p = point + TILE * .5;
	vec2 distance_to_seam = periodic_distance(p, TILE);
	vec2 seam = line_coverage(distance_to_seam, pixel, .0047);
	vec2 glint = line_coverage(periodic_distance(p + vec2(.008, -.008), TILE), pixel, .004);
	float detail = 1. - smoothstep(.07, .43, max(pixel.x, pixel.y));
	float key = studio_light(point);
	vec3 clay = mix(vec3(.794, .779, .801), vec3(.951, .908, .859), key);
	float glaze = tile_variation(floor(p / TILE)) - .5;
	float reflection = max(0., dot(eye.xz, -KEY_AXIS));
	clay += (.036 * glaze + dot(texture_grain, vec3(.022, .044, .01))) * detail;
	clay += vec3(.049, .044, .037) * key * reflection * reflection;
	clay += max(glint.x, glint.y) * .042 * detail;
	return mix(clay, vec3(.34, .314, .363), max(seam.x, seam.y) * detail * .39);
}

float chamfer(vec2 p, vec2 half_size, float cut) {
	vec2 d = abs(p) - half_size;
	return max(max(d.x, d.y), (d.x + d.y + cut) * .7071);
}

// Countersunk brass with a high rim on the sunward side and a milled slot.
vec3 fastener(vec3 metal, vec2 p, float aa, float shine) {
	float r = length(p);
	float rim = dot(p, KEY_AXIS) / max(r, .001);
	metal = mix(metal, vec3(.105, .094, .113) + .072 * rim, fill_edge(r - .046, aa));
	vec3 brass = mix(vec3(.53, .331, .179), vec3(1., .814, .556), shine * .76 + rim * .28);
	metal = mix(metal, brass, fill_edge(r - .032, aa));
	float cut = max(abs(dot(p, KEY_AXIS)) - .005, r - .021);
	return mix(metal, vec3(.205, .129, .091), fill_edge(cut, aa) * .80);
}

// One flush registration mark at the origin. The lettering, surround and
// side stripes share the plate's roughness, perspective and cast shadows.
vec3 hatch(vec3 metal, vec2 p, float aa, float shine) {
	vec2 q = p + vec2(.106, .0);
	float edge = chamfer(q, vec2(.788, .576), .094);
	vec3 paint = mix(vec3(.67, .45, .298), vec3(1., .819, .562), shine);
	metal = mix(metal, paint, .43 * fill_edge(abs(edge - .033) - .008, aa));
	metal = mix(metal, metal * .61, fill_edge(edge, aa));
	vec2 letter = q * vec2(1., -1.);
	letter.x -= letter.y * .10;
	float stems = abs(abs(letter.x) - .302);
	float stroke = min(stems, max(abs(letter.x + .98 * letter.y) * .71, abs(letter.x) - .22));
	float mark = max(stroke - .078, abs(letter.y) - .314);
	float index = max(abs(abs(q.x) - .65) - .048, abs(abs(q.y) - .472) - .011);
	return mix(metal, paint, .74 * fill_edge(min(mark, index), aa));
}

vec3 workshop(vec2 point, vec2 pixel, vec3 texture_grain, vec3 eye, out vec3 glow) {
	// Stable world-space milling with a broad skylight reflection. Its path
	// changes across the metal as the camera orbits the fixed setting sun.
	vec2 to_point = (point - focus_frame.xy) / focus_frame.z;
	float along = dot(to_point, KEY_AXIS);
	float across = dot(to_point, vec2(-KEY_AXIS.y, KEY_AXIS.x));
	float facing = dot(eye.xz, -KEY_AXIS);
	float tilt = dot(eye.xz, vec2(-KEY_AXIS.y, KEY_AXIS.x));
	float trail = across - .185 + tilt * .097;
	float warmth = exp2(-1.8 * (along - .34) * (along - .34) - 2.7 * trail * trail);
	float spec = exp2(-3.5 * (along - .18) * (along - .18) - 78. * trail * trail);
	spec *= .60 + .44 * facing;
	float shine = clamp(.54 * warmth + .58 * spec, 0., 1.);
	float span = max(pixel.x, pixel.y);
	float aa = max(.0006, span * .51);
	float fine = 1. - smoothstep(.021, .106, span);
	float detail = 1. - smoothstep(.084, .49, span);
	vec2 cell = floor(point / PLATE + .5);
	vec2 local = point - cell * PLATE;
	bool origin = all(equal(cell, vec2(0.)));
	float tint = tile_variation(cell + 41.);
	float polish = tile_variation(cell - 17.);
	float grit = dot(texture_grain, vec3(.038, .137, .082));
	vec3 base = vec3(.171, .159, .197) + warmth * vec3(.213, .132, .088);
	base += (tint - .5) * .049 * detail;
	base += vec3(.51, .336, .186) * spec * (.66 + polish * .57);
	base += grit * (.59 + 1.21 * shine);
	glow = vec3(0.);
	if (detail < .001) return base;

	// Dark expansion joint with a lit bevel and intermittent service seams.
	vec2 edge = PLATE * .5 - abs(local);
	float seam = -chamfer(local, PLATE * .5, .047);
	float rim = (edge.x < edge.y) ? sign(local.x) * KEY_AXIS.x : sign(local.y) * KEY_AXIS.y;
	float width = max(.0006, (edge.x < edge.y ? pixel.x : pixel.y) * .51);
	vec3 metal = mix(base, base * .30, fill_edge(seam - .011, width) * min(1., .016 / width));
	metal += vec3(.216, .164, .106) * rim * fill_edge(abs(seam - .021) - .007, width) * fine;
	if (fine > .001) {
		vec3 panel = metal;
		vec2 corner = local * (tint > .5 ? -1. : 1.);
		vec2 bolt = corner - (PLATE * .5 - vec2(.098, .102));
		if (dot(bolt, bolt) < .019) metal = fastener(metal, bolt, aa, shine);
		if (origin) metal = hatch(metal, local, aa, shine);
		if (polish > .80) {
			vec2 groove = corner - vec2(.90, -.46);
			float inset = chamfer(groove, vec2(.178, .251), .031);
			metal *= 1. - .38 * fill_edge(abs(inset) - .006, aa);
			vec2 bars = abs(groove) - vec2(.018, .044);
			float etch = max(max(bars.x - .071, abs(bars.y) - .008), inset);
			metal += vec3(.194, .126, .063) * fill_edge(etch, aa);
		} else if (tint < .21) {
			// Short brass gauge marks just inside the lip.
			vec2 ticks = abs(corner - vec2(-.61, .753));
			float gauge = max(min(abs(ticks.x - .137) - .019, ticks.x - .078), ticks.y - .013);
			metal = mix(metal, vec3(.78, .53, .315), .77 * fill_edge(gauge, aa));
		}
		metal = mix(panel, metal, fine);
	}

	// Stagger the recessed lamps and fade them before they turn into dots.
	if (mod(cell.x + 2. * cell.y, 5.) == 0. && (tint < .72 || origin)) {
		vec2 lamp = (polish > .52 && !origin) ?
			local.yx - vec2(-.739, 0.) : local - vec2(1.11, .187);
		float groove = chamfer(lamp, vec2(.057, .421), .018);
		float slot = rounded_box(lamp, vec2(.026, .372), .012);
		metal = mix(metal, metal * .32, fill_edge(groove, aa));
		float strip = fill_edge(slot, aa) * min(1., .024 / aa);
		float pool = max(slot, 0.);
		metal += vec3(.171, .064, .014) * exp2(-12. * pool);
		glow = vec3(.97, .48, .116) * strip + vec3(.36, .093, .015) * exp2(-43. * pool);
		glow *= 1. - smoothstep(.026, .15, span);
	}
	return mix(base, metal, detail);
}

void fragment() {
	vec2 pixel = fwidth(world_xz) * focus_width(-VERTEX.z);
	vec3 texture_grain = vec3(texture(grain, world_xz * .114).r,
		texture(grain, world_xz * .936).r, texture(grain, world_xz * vec2(.133, 2.32)).r) - .5;
	vec3 glow = vec3(0.);
	vec3 color;
	vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;
	if (dusk) {
		color = workshop(world_xz, pixel, texture_grain, eye, glow);
	} else {
		color = porcelain(world_xz, pixel, texture_grain, eye);
	}
	ALBEDO = floor_albedo(color, world_xz, max(pixel.x, pixel.y));
	EMISSION = OUTPUT_IS_SRGB ? sqrt(glow) : glow;
}
