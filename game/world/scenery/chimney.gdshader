shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

uniform float evening : hint_range(0.,1.) = 0.;
varying float opacity;

// Each sphere grows, curls away from the flue and dissolves into the breeze.
void vertex() {
	float seed = float(INSTANCE_ID)*.125;
	float phase = dot(MODEL_MATRIX[3].xz,vec2(.818,.36));
	float age = fract(TIME*.287 + phase + seed);
	float drift = .098*sin(age*8.016 + TIME*.673);
	float scale = .25+.416*age+.069*sin(age*6.4+seed*4.1);
	VERTEX *= vec3(1.,.867,.965)*scale;
	VERTEX += vec3(age*age*.687 + drift, age*1.69, -.31*age-.11*sin(seed*6.+age*9.1));
	opacity = .361*smoothstep(.0,.119,age)*(1.-smoothstep(.35,1.,age));
}

void fragment() {
	float rim = clamp(dot(normalize(NORMAL),VIEW),.0,1.);
	ALBEDO = mix(vec3(.918,.901,.827),vec3(.157,.226,.302),evening);
	ALPHA = opacity*rim;
}
