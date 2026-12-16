shader_type spatial;
render_mode cull_disabled, unshaded;

void vertex() {
	float n = UV.x;
	float group = floor(n / 3.0);
	float phase = n * 3.713;
	float t = TIME * 0.186 + 0.67 + group * 2.414 + mod(n,3.0)*0.132;
	float x = 31.0 + 4.2*sin(phase);
	float z = 15.3 + 1.2*cos(phase);
	vec3 center = vec3(-21.5+x*cos(t),10.45+group*1.7+1.55*sin(t*2.0+phase),-54.0+z*sin(t));
	vec3 tangent = normalize(vec3(-x*sin(t),3.1*cos(t*2.0+phase),z*cos(t)));
	vec3 right = normalize(cross(tangent,vec3(0.0,1.0,0.0)));
	vec3 up = cross(right,tangent);
	float beating = smoothstep(0.22,0.75,sin(TIME*1.63+phase));
	float downbeat = sin(TIME*22.0 - 0.81*UV.y+phase);
	float flap = beating*(0.62+0.26*UV.y)*downbeat;
	float bank = 0.11 + 0.22*sin(t*1.7) + 0.18*cos(t*2.0+phase);
	float angle = bank+sign(VERTEX.z)*flap;
	float y = cos(angle)*VERTEX.y+sin(angle)*VERTEX.z;
	float sideways = cos(angle)*VERTEX.z-sin(angle)*VERTEX.y;
	VERTEX = center+tangent*VERTEX.x+up*y+right*sideways;
}

void fragment() {
	ALBEDO = COLOR.rgb;
}
