shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

uniform float evening : hint_range(0.,1.) = 0.;

#include "res://assets/shaders/paint_noise.gdshaderinc"

void vertex() {
	float d = UV.y;
	float t = TIME*2.31;
	float vertical = smoothstep(-.27,.55,d);
	float w = .038*sin(UV.x*41.37-d*1.76+t*1.97)+.034*sin(UV.x*18.97+d*1.57-t);
	VERTEX.z += vertical*w;
	VERTEX.y += (1.-vertical)*w*.29;
	VERTEX.x += vertical*.032*sin(d*5.-t*2.47);
}

void fragment() {
	float s = UV.x;
	float d = UV.y;
	float v = d-.078*max(d,0.)*max(d,0.)-TIME*1.83;
	float x = s+.008*sin(4.6*v+s*19.46);
	float streak = paint_noise(vec2(x*29.,v*1.56));
	float short_streak = paint_noise(vec2(x*68.,v*3.2));
	float scatter = paint_noise(vec2(x*16.,v*7.));
	float impact = smoothstep(2.19,3.67,d+.43*scatter+.29*COLOR.a);
	float lip = 1.-smoothstep(.016,.37,abs(d+.16*(scatter-.58)));
	float edge = smoothstep(.416,.483,abs(s-.5)+.031*streak);
	float trickles = smoothstep(.64,.785,streak*.78+short_streak*.28);
	float curtain = smoothstep(-.5,.14,d);
	float source = 1.-smoothstep(-4.68,-3.82,d);
	vec3 water = mix(vec3(.017,.287,.353),vec3(.046,.367,.509),curtain);
	water *= COLOR.rgb;
	water += (.043*streak + .019*short_streak)*(.7+.6*COLOR.a);
	water *= 1.-.34*source;
	// The backlit veil stays blue beneath the brighter crest and flying spray.
	vec3 veil = mix(vec3(.053,.231,.371),vec3(.202,.427,.511),.67*streak+.33*scatter);
	water = mix(water,veil,impact);
	float foam = max(lip*.91,max(edge*.76,impact*(.185+.26*scatter)));
	foam = mix(foam,1.,trickles*.87)*(1.-.84*source);
	water = mix(water,vec3(.396,.508,.519),foam*(1.-.218*impact));
	ALBEDO = water;
	EMISSION = water*mix(.108,.23+.02*impact,evening);
	ROUGHNESS = .67;
}
