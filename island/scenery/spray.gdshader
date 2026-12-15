shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform float evening : hint_range(0.,1.) = 0.;

void vertex() {
	float seed = INSTANCE_CUSTOM.x;
	float pulse = sin(TIME*(3.2+seed)+seed*21.);
	if (INSTANCE_CUSTOM.y > .5) {
		float leap = fract(TIME*(.977+.388*seed)+seed*134.);
		float lift = leap*(1.-leap)*4.;
		VERTEX *= .51 + lift;
		VERTEX.y += (lift-.19)*(.26+.54*seed)/INSTANCE_CUSTOM.z;
		VERTEX.x += (.5-seed)*leap*.89/INSTANCE_CUSTOM.z;
		VERTEX.z += leap*.42/INSTANCE_CUSTOM.z;
	} else {
		VERTEX *= .96 + .17*pulse;
		VERTEX.y += pulse*.221;
	}
}

void fragment() {
	vec3 froth = vec3(.744,.933,.947);
	ALBEDO = froth;
	EMISSION = froth*.224*(1.-.84*evening);
	ROUGHNESS = 1.;
}
