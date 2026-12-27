// The blades and the wash underneath them share the same world-space
// pigments. The red channel holds large pools, green holds brush marks.
uniform sampler2D strokes : repeat_enable, filter_linear_mipmap;
uniform sampler2D paths : hint_default_black, repeat_disable, filter_linear;

vec3 meadow_field(vec2 p) {
	vec4 broad = textureLod(strokes, p * .068, 0.);
	vec4 marks = textureLod(strokes, p * .143 + broad.ra * .024, 0.);
	float growth = .65 * broad.r + .35 * marks.r;
	float worn = textureLod(paths, p / vec2(48.,40.) + .5, 0.).r;
	return vec3(growth, .55 * marks.g + .45 * broad.a, worn);
}

vec3 meadow_wash(vec3 field) {
	float tone = smoothstep(.17,.87,field.x + .23*(field.y-.5));
	vec3 pigment = mix(vec3(.026,.119,.073),vec3(.139,.322,.065),tone);
	pigment = grass_tone(pigment,tone);
	vec3 straw = region_id == 3 ? vec3(.54,.29,.062) : vec3(.421,.374,.104);
	float dry = smoothstep(.763,.964,field.x+.13*(field.y-.5));
	float verge = smoothstep(.02,.68,field.z + .21*(field.y-.5));
	return mix(pigment,straw,max(dry*.86,verge*.85)) * (.79+.42*field.y);
}
