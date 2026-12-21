shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Each islander wears a single material. The second UV set stores the dye
// swatch and a hemisphere occlusion bake. Sampling here preserves gradients
// on each patch without stretching its hue into a neighbouring patch.
uniform sampler2D swatches : source_color, filter_nearest, repeat_disable;

varying vec3 object_point;
varying vec4 response;
varying vec3 dye;

void vertex() {
	float slot = floor(UV2.x * 64.0);
	vec3 pigment = textureLod(swatches, vec2(UV2.x, 0.5), 0.0).rgb;
	dye = pigment * UV2.y * 1.5;
	float eyes = step(15.5, slot) * step(slot, 18.5);
	float brass = 1.0 - step(0.5, abs(slot - 21.0));
	float fiber = step(slot, 10.5) + step(18.5, slot) * step(slot, 20.5)
				+ step(21.5, slot) * step(slot, 24.5)
				+ step(34.5, slot) * step(slot, 49.5)
				+ step(51.5, slot) * step(slot, 53.5);
	float glow = 1.0 - step(0.5, abs(slot - 58.0));
	response = vec4(eyes, brass, fiber, glow);
	object_point = VERTEX;
}

float grain(vec3 p) {
	p = fract(p * vec3(.1031, .1030, .0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	// Fine nap is resolved only at portrait distance. Drop the variation
	// completely when a pixel covers more than one fleck.
	vec3 thread = object_point * 215.0;
	float resolved = 1.0 - smoothstep(.35, 1.0, length(fwidth(thread)));
	float fleck = (grain(floor(thread)) - .5) * .105 * resolved * response.z;
	float edge = max(0.0, 1.0 - dot(normalize(NORMAL), VIEW));
	float fuzz = edge * edge * response.z;
	ALBEDO = dye * (1.0 + fleck) + vec3(.026,.018,.014) * fuzz;
	METALLIC = .42 * response.y;
	SPECULAR = .21 + .21 * response.y + .16 * response.x;
	ROUGHNESS = .71 + .105 * response.z - .4 * response.x - .36 * response.y;
	EMISSION = dye * (.028 + .32 * response.w);
}

