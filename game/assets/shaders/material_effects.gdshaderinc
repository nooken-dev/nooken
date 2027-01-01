// The overrides are shared across palettes. A negative amount retains the
// artist's response for that channel even while another control is active.
#include "res://assets/shaders/paint_noise.gdshaderinc"

#ifdef MATERIAL_EFFECTS
global uniform float nooken_pbr_materials;
global uniform float nooken_normal_mapping;
global uniform float nooken_procedural_noise;
global uniform float nooken_subsurface_scattering;
global uniform float nooken_fresnel_rim_light;
global uniform float nooken_pbr_roughness;
global uniform float nooken_normal_scale;
global uniform float nooken_noise_scale;
global uniform float nooken_rim_width;
global uniform float nooken_scattering_depth;

#if defined(MATERIAL_RELIEF) && !defined(AUTHORED_NORMAL_MAP)
global uniform sampler2D nooken_brush_normals : hint_normal, repeat_enable, filter_linear_mipmap;

// UVs encode dye and motion tags. Project the map from the three local axes
// instead, blending surface slopes in a common space across rounded corners.
vec3 brush_normal(vec3 p, mat3 basis, vec3 n) {
	basis = mat3(normalize(basis[0]), normalize(basis[1]), normalize(basis[2]));
	vec3 weights = normalize(transpose(basis) * n);
	weights *= weights;
	vec2 yz = texture(nooken_brush_normals, p.yz).rg * 2. - 1.;
	vec2 xz = texture(nooken_brush_normals, p.xz).rg * 2. - 1.;
	vec2 xy = texture(nooken_brush_normals, p.xy).rg * 2. - 1.;
	vec3 slope = basis * (weights.x * vec3(0., yz) + weights.y * vec3(xz.x, 0., xz.y)
		+ weights.z * vec3(xy, 0.));
	return normalize(n + (slope - n * dot(n, slope)) * nooken_normal_mapping);
}
#endif

void finish_paint(vec3 p, mat3 basis, vec3 view, inout vec3 n, inout vec3 dye,
		inout vec3 emission, inout float metal, inout float rough, inout float spec) {
	if (nooken_pbr_materials >= 0.) {
		// Matte at zero, the authored finishes at half, polished at full.
		float response = 2. * nooken_pbr_materials;
		metal = min(1., metal * response);
		float polish = response - .42 * max(0., response - 1.);
		rough = clamp(mix(1., rough + (nooken_pbr_roughness - .5) * .95, polish), .14, 1.);
		spec = min(1., spec * polish);
	}
#if defined(MATERIAL_RELIEF) && !defined(AUTHORED_NORMAL_MAP)
	n = brush_normal(p * (.63 * nooken_normal_scale), basis, n);
#endif
	if (nooken_procedural_noise > 0.) {
		// Worn pigment follows moving parts. Fade fine detail before it aliases.
		vec2 q = (p.xy + p.z * vec2(.77, -.62)) * (7. * nooken_noise_scale);
		float footprint = length(fwidth(q));
		float wash = (paint_noise(q) - .5) * (1. - smoothstep(.45, 1., footprint));
		float fleck = (paint_noise(q * 3.61) - .5) * (1. - smoothstep(.12, .28, footprint));
		dye *= 1. + (.51 * wash + .27 * fleck) * nooken_procedural_noise;
	}
	if (nooken_fresnel_rim_light > 0.) {
		float edge = 1. - clamp(dot(n, view), 0., 1.);
		float fresnel = pow(edge, nooken_rim_width);
		emission += mix(dye, vec3(1., .92, .76), .55) * fresnel * (.36 * nooken_fresnel_rim_light);
	}
}

#ifdef MATERIAL_SCATTER
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
#define SCATTER_PAINT(softness) SSS_STRENGTH = (.08 + .6 * nooken_scattering_depth) * (softness) * nooken_subsurface_scattering;
#else
#define SCATTER_PAINT(softness) BACKLIGHT = ALBEDO * ((.10 + .9 * nooken_scattering_depth) * (softness) * nooken_subsurface_scattering);
#endif
#else
#define SCATTER_PAINT(softness)
#endif

#define FINISH_PAINT(point, softness) finish_paint(point, mat3(VIEW_MATRIX) * MODEL_NORMAL_MATRIX, VIEW, \
	NORMAL, ALBEDO, EMISSION, METALLIC, ROUGHNESS, SPECULAR); SCATTER_PAINT(softness)
#else
#define FINISH_PAINT(point, softness)
#endif

float grain_amount() {
#ifdef MATERIAL_EFFECTS
	if (nooken_procedural_noise >= 0.) return 2. * nooken_procedural_noise;
#endif
	return 1.;
}
