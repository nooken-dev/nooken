shader_type spatial;
render_mode unshaded, fog_disabled;

uniform float evening : hint_range(0.,1.) = 0.;
uniform vec2 precipitation = vec2(.0);
uniform sampler2D strokes : repeat_enable, filter_linear_mipmap;
varying vec3 bank;

void vertex() {
	bank = VERTEX;
	float phase = dot(MODEL_MATRIX[3].xz,vec2(.08,.14));
	VERTEX.y += .126*sin(TIME*.164+VERTEX.x*.5 + phase);
}

void fragment() {
	vec4 billow = texture(strokes, (bank.xy + bank.z*vec2(.71,.52))*.141);
	float light = smoothstep(-.69,1.24,bank.y+.49*(billow.a-.5)+.19*(billow.g-.5));
	float lip = (1.-smoothstep(.07,.56,dot(NORMAL,VIEW))) * smoothstep(-.41,1.,bank.y);
	vec3 day = mix(vec3(.231,.374,.587),vec3(1.62,1.53,1.46),light);
	vec3 rose = mix(vec3(.346,.153,.287),vec3(1.96,.994,.694),light);
	vec3 night = mix(vec3(.011,.027,.082),vec3(.099,.208,.398),light);
	vec3 cloud = mix(day,rose,sin(evening*PI)) + lip*vec3(.793,.597,.439);
	cloud = mix(cloud,night,evening*evening) * (.88+.18*billow.a);
	cloud *= vec3(1.)-precipitation.x*vec3(.572,.51,.437)-precipitation.y*vec3(.263,.207,.137);
	ALBEDO = cloud + vec3(.082,.119,.187)*(1.-evening);
}
