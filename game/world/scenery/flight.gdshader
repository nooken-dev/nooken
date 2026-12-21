shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform bool butterfly = false;
uniform float motion_speed = 1.;
uniform float evening : hint_range(0.,1.) = 0.;
instance uniform float offset = 0.;

mat2 turn(float a) {
	return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}

vec3 meadow_point(float leg, float seed) {
	vec3 key = leg*vec3(3.41,7.93,5.47)+seed*vec3(23.63,31.55,51.72);
	return (fract(sin(key)*4217.19)-.5)*vec3(2.45,.81,1.68);
}

void vertex() {
	float phase = butterfly ? INSTANCE_CUSTOM.g*9. : offset;
	float t = TIME*motion_speed+phase;
	if (UV.y > .001) {
		float rate = butterfly ? 22. : 7.7;
		float flap = sin(t*rate+sin(t*2.19)*.81);
		float glide = butterfly ? 1. : smoothstep(-.51,.61,sin(t*.81)+.52*sin(t*.31));
		float angle = butterfly ? .43+.91*flap : .022+.45*flap*glide*sqrt(UV.y);
		angle *= sign(VERTEX.x);
		mat2 bend = turn(angle);
		VERTEX.xy = bend * VERTEX.xy;
		NORMAL.xy = bend * NORMAL.xy;
	}
	if (butterfly) {
		// Interpolate neighboring waypoints with shared tangents so a turn
		// carries its heading into the next leg.
		float clock = t*(.62+.29*INSTANCE_CUSTOM.r);
		float leg = floor(clock);
		float f = fract(clock);
		vec3 a = meadow_point(leg,phase);
		vec3 b = meadow_point(leg+1.,phase);
		vec3 start = (b-meadow_point(leg-1.,phase))*.5;
		vec3 end = (meadow_point(leg+2.,phase)-a)*.5;
		vec3 curve = (a-b)*2.+start+end;
		vec3 ease = (b-a)*3.-2.*start-end;
		vec3 travel = (3.*curve*f+2.*ease)*f+start;
		mat2 yaw = turn(-atan(travel.x,travel.z));
		VERTEX.xz = yaw*VERTEX.xz;
		NORMAL.xz = yaw*NORMAL.xz;
		VERTEX += ((curve*f+ease)*f+start)*f+a;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb*(butterfly ? .19 : .107)*(1.-.87*evening);
	ROUGHNESS = .83;
}
