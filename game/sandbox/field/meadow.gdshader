shader_type spatial;
render_mode world_vertex_coords, unshaded, cull_disabled, fog_disabled;

uniform sampler2D gusts : repeat_enable, filter_linear;
uniform float wind_time;
uniform float thinning;
uniform float detail;
uniform float detail_radius;
uniform vec2 detail_focus;
uniform vec2 wake[5];
uniform float trail_length;
uniform vec4 device_footprints[8];
uniform int device_count;

const vec3 SOIL_COLOR = vec3(.67, .688, .719);

varying vec3 pigment;
varying vec2 to_feet;
varying flat float soil;

vec3 part_grass(vec2 foot) {
	vec2 offset = foot - wake[0];
	float radius = length(offset);
	float pressure = 1. - smoothstep(.17, .68, radius);
	// Find the strongest part of the curved wake. Pressure falls along
	// the path as well as across it, leaving the outer blades to rise first.
	if (trail_length > .001 && radius < trail_length + .68) {
		for (int i = 0; i < 4; i++) {
			vec2 step_dir = wake[i + 1] - wake[i];
			float t = clamp(dot(foot - wake[i], step_dir) / max(dot(step_dir, step_dir), .0001), 0., 1.);
			vec2 delta = foot - mix(wake[i], wake[i + 1], t);
			float age = (float(i) + t) * .25;
			float weight = 1. - smoothstep(.17, .68 - age * .24, length(delta));
			weight *= 1. - smoothstep(0., 1., age);
			if (weight > pressure) {
				pressure = weight;
				offset = delta;
			}
		}
	}
	return vec3(offset / max(length(offset), .12), pressure);
}

float grass_clearance(vec2 foot) {
	float coverage = 1.;
	for (int i = 0; i < device_count; i++) {
		vec4 pose = device_footprints[i];
		vec2 offset = foot - pose.xy;
		if (dot(offset, offset) > 10.) continue;
		vec2 along_x = pose.zw;
		vec2 local = vec2(dot(offset, along_x), dot(offset, vec2(-along_x.y, along_x.x)));
		// Match the rounded edge of the prop's stitched ground mat.
		vec2 q = abs(local - vec2(.335, .325)) - vec2(2.455, 1.33) + .46;
		float edge = length(max(q, vec2(0.))) + min(max(q.x, q.y), 0.) - .46;
		coverage = min(coverage, smoothstep(.02, .2, edge));
	}
	return coverage;
}

void vertex() {
	soil = VERTEX.y < -.001 ? 1. : 0.;
	if (soil > .5) {
		// The ground plane sits just beneath the roots.
		pigment = SOIL_COLOR;
	} else {
		// Every plot gets an independent scatter. The wind and the wake
		// sample that same world-space root for every vertex of a stem.
		bool blossom = COLOR.a < .5;
		vec2 root = (MODEL_MATRIX * vec4(UV.x, 0., UV.y, 1.)).xz;
		vec2 drift = fract(MODEL_MATRIX[3].xz * vec2(.821, .329) + COLOR.r * vec2(13., 29.)) - .5;
		vec2 foot = root + drift * (blossom ? .24 : .048);
		float t = UV2.y;
		float field = textureLod(gusts, foot * .045, 0.).r;
		vec2 moving = foot + vec2(-.63, .31) * wind_time;
		float wind = textureLod(gusts, moving * .019 + field * .023, 0.).r;
		float ripple = textureLod(gusts, moving * .062, 0.).r - .5;
		vec2 lean = vec2(.43 + 1.16 * (wind - .48), -.23 + (field - .5) * .4);
		lean += vec2(.37, .59) * ripple;
		lean += .027 * sin(wind_time * 3.1 + foot.y * 15. + COLOR.g * 2.);
		vec3 part = part_grass(foot);
		vec2 right = INV_VIEW_MATRIX[0].xz;
		float height = VERTEX.y;
		if (blossom) {
			float patch = textureLod(gusts, foot * .019 + vec2(.145, .138), 0.).r;
			float scale = smoothstep(.34, .56, patch - .22 * COLOR.r) * smoothstep(2.2, 4.1, length(foot));
			vec2 petal = VERTEX.xz - root;
			height = (height - dot(petal, INV_VIEW_MATRIX[2].xz) * .35) * scale;
			VERTEX.xz = foot + (petal + right * UV2.x * .005) * scale;
			lean *= .41;
			pigment = mix(vec3(.4, .418, .44), vec3(1.09), COLOR.g);
			if (COLOR.g == 0.) pigment = vec3(.68, .7, .73);
		} else {
			float size = COLOR.a < .9 ? 1. - thinning : 1.;
			height *= (.75 + field * .37) * size;
			lean += vec2(COLOR.rg - .5) * .48;
			float width = (.017 + .016 * COLOR.b) * UV2.x * size * (1. + .68 * thinning);
			vec2 side = right + vec2(right.y, -right.x) * (COLOR.g - .5) * (t - .38);
			VERTEX.xz = foot + side * width;
			float sheen = .16 * (field - .53) + .15 * (wind - .55) + .08 * ripple;
			float light = .665 + .254 * t + (COLOR.b - .5) * .055 + sheen + .018 * thinning;
			light += UV2.x * (.032 + (COLOR.g - .5) * .05);
			pigment = vec3(light, light + .017, light + .045);
		}
		vec2 offset = foot - detail_focus;
		float inner = detail_radius - 3.;
		float visibility = detail * (1. - smoothstep(inner * inner, detail_radius * detail_radius, dot(offset, offset)));
		// Fade the nearest roots when the lens is level with the blades.
		vec3 to_camera = INV_VIEW_MATRIX[3].xyz - vec3(foot.x, 0., foot.y);
		visibility *= smoothstep(1., 3.24, dot(to_camera, to_camera));
		VERTEX.xz = mix(foot, VERTEX.xz, visibility);
		pigment = mix(SOIL_COLOR, pigment, visibility);
		float clearance = grass_clearance(foot);
		height *= clearance * visibility;
		float bent = .37 + t * .63;
		VERTEX.xz += height * bent * mix(lean, lean * .36 + part.xy * .83, part.z);
		VERTEX.y = height * (1. - .17 * dot(lean, lean) * t) * (1. - .86 * part.z) - .008 * (1. - clearance);
	}
	to_feet = VERTEX.xz - wake[0];
}

void fragment() {
	// Keep the view of the scene open when the camera orbits underneath.
	if (soil > .5 && !FRONT_FACING) discard;
	vec2 body = (to_feet + vec2(.56, .35)) * vec2(1.39, 1.9);
	float shade = .19 * exp(-dot(body, body)) + .29 * exp(-10. * dot(to_feet, to_feet));
	vec3 color = pigment * (1. - shade);
	ALBEDO = OUTPUT_IS_SRGB ? 1.055 * pow(color, vec3(1. / 2.4)) - .055 : color;
}
