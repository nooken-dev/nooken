shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/shaders/material_effects.gdshaderinc"

// Each islander wears a single material. The second UV set stores the dye
// swatch and a hemisphere occlusion bake. Sampling here preserves gradients
// on each patch without stretching its hue into a neighbouring patch.
uniform sampler2D swatches : source_color, filter_nearest, repeat_disable;

// The same material serves every resident. Only the moving facial surfaces
// carry a displacement and an expression weight in the colour stream.
instance uniform vec4 expression = vec4(0.0);

varying vec3 object_point;
varying vec4 response;
varying vec3 dye;

void vertex() {
	if (expression.x > 0.0) {
		vec3 travel = (COLOR.rgb * 255.0 - 128.0) * vec3(0.0005, 0.0008, 0.0005);
		if (expression.x < 2.5) {
			VERTEX += travel * expression.y;
			VERTEX.y += COLOR.a * expression.z;
		} else {
			VERTEX += travel * mix(expression.y, expression.z, COLOR.a);
			// Keep the jaw open while drawing in the lip corners for surprise.
			float lips = clamp((fract(UV2.x * 64.0) - 0.5) / 0.375, 0.0, 1.0);
			float purse = lips * abs(expression.w);
			VERTEX.y -= 0.35 * abs(VERTEX.x) * purse;
			VERTEX.x *= 1.0 - 0.51 * purse;
		}
	}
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
	float fleck = (grain(floor(thread)) - .5) * .105 * resolved * response.z * grain_amount();
	float edge = max(0.0, 1.0 - dot(normalize(NORMAL), VIEW));
	float fuzz = edge * edge * response.z;
	ALBEDO = dye * (1.0 + fleck) + vec3(.026,.018,.014) * fuzz;
	METALLIC = .42 * response.y;
	SPECULAR = .21 + .21 * response.y + .16 * response.x;
	ROUGHNESS = .71 + .105 * response.z - .4 * response.x - .36 * response.y;
	EMISSION = dye * (.028 + .32 * response.w);
	if (expression.x == 1.0) {
		SPECULAR = 0.94 * (1.0 - expression.y);
		ROUGHNESS = 0.24 + 0.32 * expression.y;
		RADIANCE = vec4(dye * 0.28, 0.91);
	}
	FINISH_PAINT(object_point, .62 * response.z)
}

