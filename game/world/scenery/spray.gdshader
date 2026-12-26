shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform float evening : hint_range(0.,1.) = 0.;

varying vec2 froth;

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
	// Local height after the splash motion, in metres from its emitter.
	froth = vec2(NORMAL.y+.12*INSTANCE_CUSTOM.y+.07*(seed-.5),VERTEX.y*INSTANCE_CUSTOM.z);
}

void fragment() {
	float crown = smoothstep(-.41,.61,froth.x);
	float glint = smoothstep(.907,.978,dot(NORMAL,vec3(.397,.56,.728)));
	float edge = 1.-smoothstep(.07,.49,dot(NORMAL,VIEW));
	vec3 foam = mix(vec3(.218,.363,.429),vec3(.321,.467,.489),crown);
	foam = mix(foam,vec3(.411,.532,.531),max(glint,.74*edge));
	// Light scattered in the churn softens the lower rim all the way to the pool.
	float contact = .85*(1.-smoothstep(-.12,.087,froth.y));
	vec3 pool = mix(vec3(.773,.876,.89),vec3(.132,.231,.367),evening);
	vec3 scatter = foam*mix(.107,.316,evening)+glint*vec3(.046,.051,.059);
	ALBEDO = foam*(1.-contact);
	EMISSION = mix(scatter,pool,contact);
	ROUGHNESS = 1.;
}
