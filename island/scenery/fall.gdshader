shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

uniform float evening : hint_range(0.,1.) = 0.;
varying vec3 flow;

float ripple(vec2 p) {
	vec3 q = fract(p.xyx*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float ribbon(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(ripple(i),ripple(i+vec2(1.,0.)),f.x),
		mix(ripple(i+vec2(0.,1.)),ripple(i+vec2(1.)),f.x),f.y);
}

void vertex() {
	float d = UV.y;
	float t = TIME*2.31;
	float vertical = smoothstep(-.27,.55,d);
	float w = .038*sin(UV.x*41.37-d*1.76+t*1.97)+.034*sin(UV.x*18.97+d*1.57-t);
	VERTEX.z += vertical*w;
	VERTEX.y += (1.-vertical)*w*.29;
	VERTEX.x += vertical*.032*sin(d*5.-t*2.47);
	flow = VERTEX;
}

void fragment() {
	float s = UV.x;
	float d = UV.y;
	float v = d-.078*max(d,0.)*max(d,0.)-TIME*1.83;
	float x = s+.008*sin(4.6*v+s*19.46);
	float streak = ribbon(vec2(x*29.,v*1.56));
	float short_streak = ribbon(vec2(x*68.,v*3.2));
	float scatter = ribbon(vec2(x*16.,v*7.));
	float impact = smoothstep(2.03,3.64,d+.52*scatter);
	float lip = 1.-smoothstep(.016,.37,abs(d+.16*(scatter-.58)));
	float edge = smoothstep(.416,.483,abs(s-.5)+.031*streak);
	float trickles = smoothstep(.64,.785,streak*.78+short_streak*.28);
	float curtain = smoothstep(-.5,.14,d);
	vec3 water = mix(vec3(.018,.349,.397),vec3(.062,.496,.645),curtain);
	water += .074*streak + .031*short_streak;
	float foam = max(impact,max(lip*.87,edge*.82));
	foam = mix(foam,1.,trickles*.81);
	water = mix(water,vec3(.843,.975,.959),foam);
	ALBEDO = water;
	EMISSION = water*(.22+.093*foam)*(1.-.82*evening);
	ROUGHNESS = .67;
}
