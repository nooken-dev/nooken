shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform float evening : hint_range(0.,1.) = 0.;
varying float flicker;

void vertex() {
	float phase = INSTANCE_CUSTOM.x*12.567 + TIME*INSTANCE_CUSTOM.y;
	vec3 sway = vec3(.471*sin(phase),.183*sin(phase*2.166),.24*cos(phase*1.67));
	vec3 origin = (MODELVIEW_MATRIX*vec4(sway,1.)).xyz;
	VERTEX = origin+vec3(VERTEX.xy,0.);
	MODELVIEW_MATRIX = mat4(1.);
	flicker = smoothstep(-.591,.762,sin(phase*2.753));
}

void fragment() {
	float d = dot(UV-.5,UV-.5);
	float core = 1.-smoothstep(.0018,.0067,d);
	float halo = exp(-29.*d);
	ALBEDO = mix(vec3(.639,.991,.119),vec3(2.46,2.722,1.12),core);
	ALPHA = (core+.47*halo)*flicker*smoothstep(.427,.878,evening);
}
