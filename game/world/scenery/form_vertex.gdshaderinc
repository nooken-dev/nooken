// Draw the same silhouette for the painted mesh and the cutaway depth pass.
// Keep the same instance-uniform slots in both paint shaders and the depth pass.
instance uniform float door_open : hint_range(0.,1.) = 0.;
#include "res://world/regions/foliage.gdshaderinc"
varying float facing_up;
varying vec3 local_pos;
varying float haze;
varying float tide_height;
varying flat int pigment;

// Tags and flex come from Blender's baked glTF surface. One surface per object
// keeps the flowers, leaves and little bits of brass in a single draw.
void vertex() {
	local_pos = VERTEX;
	grove = grove_seed(MODEL_MATRIX[3].xz);
	facing_up = (mat3(MODEL_MATRIX)*NORMAL).y;
	vec3 anchor = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	haze = smoothstep(21.,96.,distance(CAMERA_POSITION_WORLD,anchor));
	tide_height = anchor.y;
	pigment = int(round(UV.x*32.));
#ifndef FORM_STATIC
	float flex = UV.y;
	if (flex < -.5) {
		// All door hardware shares the leaf's negative motion mask.
		float theta = door_open*1.473;
		vec2 hinge = vec2(-.667,1.988);
		mat2 swing = mat2(vec2(cos(theta),-sin(theta)),vec2(sin(theta),cos(theta)));
		VERTEX.xz = hinge+swing*(VERTEX.xz-hinge);
		NORMAL.xz = swing*NORMAL.xz;
	} else if (flex > 0.001) {
		float phase = TIME*1.74 + dot(anchor.xz, vec2(.73,.54));
		float breeze = sin(phase) + 0.58*sin(phase*1.731 + anchor.y*.61);
		vec3 sway = vec3(.034*breeze, .005*sin(phase*1.55), .021*cos(phase*1.07));
		VERTEX += transpose(mat3(MODEL_MATRIX)) * sway * flex;
	}
#endif
	if (pigment == 12 || pigment == 15) {
		NORMAL = normalize(NORMAL + vec3(0.,.24,0.));
	}
}
