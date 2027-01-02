// Ground lights follow the orbit pivot. The low sun stays in world space
// so a cast shadow stays on the same side of a device as the view turns.
uniform bool dusk;
uniform vec2 ground_half_size;
uniform float soft_focus = .35;
uniform float focus_band = 1.327;
uniform vec4 focus_frame = vec4(0., 0., 6.3, 32.); // Ground XZ, visible height, depth of the pivot.
uniform vec4 device_footprints[8];
uniform int device_count;
const vec2 KEY_AXIS = vec2(.5547, -.83205);

// Widen the pixel footprint away from the focus plane. This suppresses
// distant shimmer on renderers without a depth-of-field pass.
float focus_width(float depth) {
	return 1. + 2. * soft_focus * smoothstep(.36, .91, abs(depth - focus_frame.w) / (focus_frame.z * focus_band));
}

float studio_light(vec2 point) {
	vec2 p = (point - focus_frame.xy) / focus_frame.z;
	float along = dot(p, KEY_AXIS) - .34;
	float across = dot(p, vec2(-KEY_AXIS.y, KEY_AXIS.x)) - .12;
	// A broad strip of skylight with a narrower, grazing reflection.
	float falloff = exp2(-1.7 * along * along - 2.8 * across * across);
	float strip = exp2(-2.6 * along * along - 18.0 * across * across);
	return .68 * falloff + .32 * strip;
}

float tile_variation(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(.1031, .1030, .0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec2 periodic_distance(vec2 point, float spacing) {
	return abs(fract(point / spacing + .5) - .5) * spacing;
}

vec2 line_coverage(vec2 distance, vec2 pixel, float radius) {
	// Intersect a stroke with the projected pixel's width in world space.
	vec2 reach = max(pixel * .5, vec2(.0005));
	vec2 high = min(distance + reach, vec2(radius));
	vec2 low = max(distance - reach, vec2(-radius));
	return clamp((high - low) / (2.0 * reach), vec2(0.0), vec2(1.0));
}

float rounded_box(vec2 point, vec2 half_extent, float radius) {
	vec2 edge = abs(point) - half_extent + radius;
	return length(max(edge, vec2(0.0))) + min(max(edge.x, edge.y), 0.0) - radius;
}

// Scaled local X identifies the projector (.76), round stage (.90) and
// mail mat (1.0). Distances are in world metres for both shadow and grass.
float deck_edge(vec2 offset, vec2 axis) {
	float scale = max(length(axis), .0001);
	if (scale > .83 && scale < .95) return length(offset) - 2. * scale;
	vec2 right = axis / scale;
	vec2 local = vec2(dot(offset, right), dot(offset, vec2(-right.y, right.x)));
	if (scale <= .83) return rounded_box(local, vec2(2.45, 1.53) * scale, .305 * scale);
	return rounded_box(local - vec2(.335, .325), vec2(2.455, 1.33), .46);
}

float contact_shadows(vec2 point, float pixel) {
	float shadow = 0.0;
	for (int i = 0; i < device_count; i++) {
		vec4 pose = device_footprints[i];
		vec2 delta = point - pose.xy;
		if (dot(delta, delta) > 25.0) continue;
		float contact = deck_edge(delta, pose.zw);
		float cast_edge = deck_edge(delta + KEY_AXIS * (dusk ? .67 : .35), pose.zw);
		float softening = min(pixel, .45);
		float band = .24 * (1.0 - smoothstep(-.03, .19 + softening, contact));
		float penumbra = .16 * (1.0 - smoothstep(-.15, .32 + softening, cast_edge));
		shadow = max(shadow, band + penumbra);
	}
	return shadow * (1.0 - smoothstep(.24, .80, pixel));
}

float floor_clearance(vec2 point) {
	vec2 inset = ground_half_size - abs(point);
	return min(inset.x, inset.y);
}

// A flush border, ten centimetres wide at close range. At overview scale
// keep a pixel of contrast even when the tile seams have faded away.
float rim_coverage(vec2 point) {
	float inset = floor_clearance(point);
	float pixel = clamp(fwidth(inset), .0001, 1.);
	float width = max(.10, pixel * 1.35);
	return 1. - smoothstep(width - .5 * pixel, width + .5 * pixel, inset);
}

const vec3 RIM_DARK = vec3(.95, .73, .50);
const vec3 RIM_LIGHT = vec3(.33, .29, .37);

// Hard floors use display-referred pigments. Convert only once, after
// applying the soft contact at each visible device.
vec3 shade_floor(vec3 color, vec2 point, float pixel) {
	float shade = contact_shadows(point, pixel);
	color *= 1. - shade * (dusk ? vec3(1.48, 1.26, .97) : vec3(1., .95, .81));
	color = max(color, vec3(0.));
	return OUTPUT_IS_SRGB ? color : pow((color + .055) / 1.055, vec3(2.4));
}

vec3 floor_albedo(vec3 color, vec2 point, float pixel) {
	color = mix(color, dusk ? RIM_DARK : RIM_LIGHT, .68 * rim_coverage(point));
	return shade_floor(color, point, pixel);
}

// The surface already includes its own diffuse response. Accept only the
// shadow of the key to keep the illustrated palette stable across drivers.
void light() {
	DIFFUSE_LIGHT += vec3(1.) - (1. - ATTENUATION) * (dusk ?
		vec3(.56, .46, .29) : vec3(.31, .29, .23));
}
