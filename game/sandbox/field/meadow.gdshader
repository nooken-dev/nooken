shader_type spatial;
render_mode world_vertex_coords, ambient_light_disabled, specular_disabled, cull_disabled;

uniform sampler2D gusts : repeat_enable, filter_linear;
uniform float wind_time;
uniform float thinning;
uniform float detail;
uniform float detail_radius;
uniform vec2 detail_focus;
#include "res://sandbox/field/lighting.gdshaderinc"

const vec3 SOIL_COLOR = vec3(.67, .688, .719);

varying vec3 pigment;
varying vec2 world_xz;
varying flat float soil;

float grass_clearance(vec2 foot) {
	float coverage = 1.;
	for (int i = 0; i < device_count; i++) {
		vec4 pose = device_footprints[i];
		vec2 offset = foot - pose.xy;
		if (dot(offset, offset) > 10.) continue;
		float edge = deck_edge(offset, pose.zw);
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
		// Every plot gets an independent scatter. The wind samples
		// the same world-space root for every vertex of a stem.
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
		visibility *= smoothstep(.14, .58, floor_clearance(foot));
		// Fade the nearest roots when the lens is level with the blades.
		vec3 to_camera = INV_VIEW_MATRIX[3].xyz - vec3(foot.x, 0., foot.y);
		visibility *= smoothstep(1., 3.24, dot(to_camera, to_camera));
		VERTEX.xz = mix(foot, VERTEX.xz, visibility);
		pigment = mix(SOIL_COLOR, pigment, visibility);
		float clearance = grass_clearance(foot);
		height *= clearance * visibility;
		float bent = .37 + t * .63;
		VERTEX.xz += height * bent * lean;
		VERTEX.y = height * (1. - .17 * dot(lean, lean) * t) - .008 * (1. - clearance);
	}
	world_xz = VERTEX.xz;
}

void fragment() {
	// Keep the view of the scene open when the camera orbits underneath.
	if (soil > .5 && !FRONT_FACING) discard;
	float key = studio_light(world_xz);
	vec3 cast = dusk ? mix(vec3(.114, .129, .205), vec3(.72, .484, .369), key)
		: mix(vec3(.79, .821, .935), vec3(1.06, .986, .915), key);
	vec3 color = pigment * cast;
	if (soil > .5) {
		vec3 rim = dusk ? RIM_DARK : RIM_LIGHT;
		color = mix(color, pow((rim + .055) / 1.055, vec3(2.4)), .68 * rim_coverage(world_xz));
	}
	color *= 1. - contact_shadows(world_xz, 0.) * vec3(1.36, 1.27, 1.06);
	ALBEDO = OUTPUT_IS_SRGB ? 1.055 * pow(color, vec3(1. / 2.4)) - .055 : color;
}
