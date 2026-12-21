shader_type spatial;
render_mode unshaded;

uniform float evening : hint_range(0.,1.) = 0.;
uniform vec2 precipitation = vec2(.0);
varying float altitude;

void vertex() {
	altitude = VERTEX.y;
	float phase = dot(MODEL_MATRIX[3].xz,vec2(.08,.14));
	VERTEX.y += .126*sin(TIME*.164+VERTEX.x*.5 + phase);
}

void fragment() {
	float light = smoothstep(-.97,1.64,altitude);
	vec3 day = COLOR.rgb*mix(vec3(.687,.821,1.),vec3(1.74,1.67,1.59),light);
	vec3 night = mix(vec3(.027,.063,.141),vec3(.14,.194,.326),light);
	vec3 cloud = mix(day,night,evening);
	cloud *= vec3(1.)-precipitation.x*vec3(.572,.51,.437)-precipitation.y*vec3(.263,.207,.137);
	ALBEDO = cloud;
}
