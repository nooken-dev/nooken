shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float evening : hint_range(0.,1.) = 0.;
uniform float wave_speed = 1.;
uniform float wave_height = 1.;

varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
	float rolling = sin(TIME*wave_speed*1.42 + dot(world,vec2(.41,.69)));
	VERTEX.y += wave_height*(.047*rolling + .014*sin(TIME*wave_speed*.67+world.x*.83));
}

void fragment() {
	// Use metres along the shore. One bay may have a continuous cliff, while
	// another has several tiny rock skerries, each with its own 0..1 strip.
	float x = world.x;
	float t = TIME*wave_speed*1.48;
	float d = UV.y*2.199-.816;
	float broken = .064*sin(x*4.81+t)+.047*cos(x*10.1-t*1.17)+.032*sin(x*16.33+t*1.41);
	float line = d - .127*sin(x*1.62+t) + broken;
	float flecks = smoothstep(-.19,.59,sin(x*6.19+.33*t)+.72*sin(15.71*x+.19*t));
	float aa = min(.094,fwidth(line)*.411);
	float edge = 1.-smoothstep(.069-aa,.217+aa,line);
	float next = (1.-smoothstep(.016-aa,.074+aa,abs(line-.343)))*(.26+.54*flecks);
	float lace = (1.-smoothstep(-aa,.041+aa,abs(line-.684)))*flecks;
	float strength = max(edge,max(next,lace*.78));
	float opacity = .457*(1.-smoothstep(.117,1.127,d));
	float tip = 1.-smoothstep(.431,.499,abs(UV.x-.5));
	vec3 day = mix(vec3(.011,.261,.298),vec3(.876,.957,.974),strength);
	ALBEDO = mix(day,day*vec3(.171,.273,.471),evening);
	ALPHA = max(opacity,strength*.86)*tip;
}
