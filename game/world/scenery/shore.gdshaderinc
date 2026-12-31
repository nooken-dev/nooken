#ifndef NOOKEN_SHORE
#define NOOKEN_SHORE

// Both coast meshes have a ring at UV.x = 0, on the mean tide plane.
// Evaluate the same two swells at the vertices so the wet band follows
// the moving water without sampling scene depth or adding a second pass.
float wash_height(vec2 p, float seconds) {
	return .047*sin(seconds*1.42 + dot(p,vec2(.41,.69)))
		+ .014*sin(seconds*.67 + p.x*.83);
}

// The authored beach slopes more gently above the lip. Convert height
// to metres along its profile, positive when the sea moves up the beach.
float wash_distance(float tide_height) {
	return tide_height * (tide_height > 0. ? 2.4 : 1.65);
}

// Shared by the wet beach and the sand visible through the shallow shelf.
vec3 wet_sand(int region) {
	if (region == 1) return vec3(.847,.479,.28);
	if (region == 2) return vec3(.234,.306,.329);
	if (region == 3) return vec3(.429,.216,.101);
	if (region == 4) return vec3(.106,.141,.194);
	return vec3(.397,.269,.146);
}
#endif
