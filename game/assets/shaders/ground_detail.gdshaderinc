// A single material per terrain batch. The constants work in standalone art
// previews too. The first edit binds the shared visual effects uniforms.
#ifdef GROUND_TUNING
global uniform float nooken_ground_detail;
global uniform float nooken_ground_scale;
global uniform float nooken_ground_wetness;
global uniform float nooken_pbr_materials;
global uniform float nooken_pbr_roughness;
global uniform float nooken_procedural_noise;
global uniform float nooken_noise_scale;
global uniform float nooken_normal_mapping;
global uniform float nooken_normal_scale;
#else
const float nooken_ground_detail = .5;
const float nooken_ground_scale = 1.;
const float nooken_ground_wetness = .5;
const float nooken_pbr_materials = .5;
const float nooken_pbr_roughness = .5;
const float nooken_procedural_noise = .5;
const float nooken_noise_scale = 1.;
const float nooken_normal_mapping = .5;
const float nooken_normal_scale = 1.;
#endif

float ground_grain() {
	return nooken_procedural_noise < 0. ? .5 : nooken_procedural_noise;
}

#ifndef GRASS_BLADES
// Resolve the gradient of the filtered height in local XZ. The mesh UVs
// already encode paths and shore distances and have no tangent basis.
void finish_ground(vec2 p, mat3 basis, float height, float fleck, float wet,
		inout vec3 color, inout vec3 normal, inout float rough, inout float spec) {
	float reflectivity = nooken_pbr_materials < 0. ? .5 : nooken_pbr_materials;
	float relief = nooken_normal_mapping < 0. ? .5 : nooken_normal_mapping;
	float detail = nooken_ground_detail;
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	float area = dx.x * dy.y - dx.y * dy.x;
	vec2 gradient = vec2(dy.y, -dy.x) * dFdx(height) + vec2(-dx.y, dx.x) * dFdy(height);
	gradient *= sign(area) / max(abs(area), 1.e-9);
	// Limit slopes at oblique angles and where the stamp changes material.
	gradient = clamp(gradient * .022, vec2(-.41), vec2(.41));
	vec3 slope = basis * vec3(gradient.x, 0., gradient.y);
	normal = normalize(normal - (slope - normal * dot(normal,slope)) * (4. * detail * relief));
	float grain = detail * ground_grain();
	float damp = wet * detail * (nooken_ground_wetness - .5);
	color *= (1. + fleck * grain) * (vec3(1.) - vec3(.94,.78,.65) * damp);
	float polish = 2. * reflectivity;
	float surface = rough + (nooken_pbr_roughness-.5) * .95 - .23 * fleck * grain - .76 * damp;
	rough = clamp(mix(1.,surface,polish), .17, 1.);
	spec = clamp(spec * polish, 0., 1.);
}

#define FINISH_GROUND(pos, height, fleck, wet) finish_ground(pos, mat3(VIEW_MATRIX) * MODEL_NORMAL_MATRIX, \
	height, fleck, wet, ALBEDO, NORMAL, ROUGHNESS, SPECULAR)

#ifndef PAINTED_GARDEN
// Reuse the brush atlas at two frequencies. Mip filtering removes distant
// flecks and softens relief as the camera pulls away from the surface.
vec2 ground_marks(vec2 p) {
	vec2 uv = p * nooken_ground_scale;
	vec2 marks = vec2(0.);
	if (nooken_ground_detail > 0.) {
		if (nooken_normal_mapping != 0.) {
			vec4 ridges = texture(strokes, uv * (.57 * nooken_normal_scale));
			marks.x = dot(ridges.gba,vec3(.43,.25,.32));
		}
		if (nooken_procedural_noise != 0.) {
			vec4 dabs = texture(strokes, uv * (.81 * nooken_noise_scale) + vec2(.13,.67));
			marks.y = dot(dabs.gba-.5,vec3(.93,.58,.35));
		}
	}
	return marks;
}
#endif
#endif
