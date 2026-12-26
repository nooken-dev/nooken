shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform vec4 mint : source_color;
uniform vec4 iris : source_color;
uniform vec4 cream : source_color;
uniform vec4 glass : source_color;
uniform mat3 forewing = mat3(1.0);
uniform mat3 hindwing = mat3(1.0);

// Both pairs share a draw. Mirror the two right shoulder rotations on the left.
void vertex() {
	bool upper = UV2.x < 0.5;
	mat3 stroke = upper ? forewing : hindwing;
	vec3 hinge = upper ? vec3(0.092, -0.023, -0.073) : vec3(0.081, -0.054, -0.065);
	vec3 mirror = vec3(sign(VERTEX.x), 1.0, 1.0);
	VERTEX = mirror * (hinge + stroke * (mirror * VERTEX - hinge));
	NORMAL = mirror * (stroke * (mirror * NORMAL));
}

// The two sides meet along the scalloped edge. Each coloured region is part
// of the closed mesh and writes depth, including the fine veins and spots.
void fragment() {
	float grazing = 1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float tint = smoothstep(0.13, 0.88, UV2.y + grazing * 0.27);
	float region = fract(UV2.x * 2.0);
	if (region < 0.25) {
		vec3 opal = mix(mint.rgb, iris.rgb, tint);
		ALBEDO = mix(opal, glass.rgb, 0.08) * (0.84 + 0.13 * grazing);
	} else if (region < 0.5) {
		ALBEDO = mix(glass.rgb, iris.rgb, tint) * (0.69 + 0.24 * grazing);
	} else if (region < 0.75) {
		ALBEDO = mix(cream.rgb, mint.rgb, 0.12);
	} else {
		ALBEDO = cream.rgb * 1.16;
	}
}
