// Draw the same silhouette for the painted mesh and the cutaway depth pass.
// Keep the same instance-uniform slots in both paint shaders and the depth pass.
instance uniform float door_open : hint_range(0.,1.) = 0.;
#ifndef FORM_STATIC
global uniform float nooken_vertex_wind;
global uniform vec2 nooken_wind_heading;
#endif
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
		vec3 sway = vec3(.042*breeze, .008*sin(phase*1.55), .024*cos(phase*1.07));
		if (pigment == 12) {
			float ripple = sin(phase*2.36+dot(local_pos,vec3(4.21,6.64,5.9)));
			sway += NORMAL * (.017*ripple);
		}
		sway.xz = nooken_wind_heading * sway.x + vec2(-nooken_wind_heading.y,nooken_wind_heading.x) * sway.z;
		VERTEX += transpose(mat3(MODEL_MATRIX)) * sway * (flex * nooken_vertex_wind);
	}
#endif
	if (pigment == 12 || pigment == 15) {
		NORMAL = normalize(NORMAL + vec3(0.,.24,0.));
	}
}
