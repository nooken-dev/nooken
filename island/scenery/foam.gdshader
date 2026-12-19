shader_type spatial;
render_mode blend_mix, depth_draw_never, unshaded;

uniform bool plunge = false;
uniform float evening : hint_range(0.,1.) = 0.;
uniform float wave_speed = 1.;
uniform float wave_height = 1.;

void vertex() {
	vec2 world = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
	float rolling = sin(TIME*wave_speed*1.42 + dot(world,vec2(.41,.69)));
	VERTEX.y += wave_height*(.047*rolling + .014*sin(TIME*wave_speed*.67+world.x*.83));
}

void fragment() {
	vec2 p = UV*2.-1.;
	float r = length(p);
	float a = atan(p.y,p.x);
	float phase = TIME*wave_speed*1.05;
	float b = sin(3.*a+phase) + .73*sin(11.*a-phase*1.43) + .46*sin(21.*a + phase);
	float edge = r+.031*b;
	float lace = smoothstep(-.18,.43,sin(9.*a+phase*.73)+.62*sin(24.*a-phase*.59));
	float wake = 1.-smoothstep(.01,.055,abs(edge-.68-.045*sin(phase*1.34)));
	float ring = 1.-smoothstep(.0,.027,abs(edge-.846-.039*sin(phase*1.53)));
	float foam = plunge ? (1.-smoothstep(.369,.64,edge)) : (1.-smoothstep(.376,.574,edge))*.63;
	float churn = max(foam,max(ring*lace*.59,wake*(.47+.34*lace)));
	float sea = 1.-smoothstep(.449,.939,r);
	vec3 pigment = mix(vec3(.077,.452,.392),vec3(.936,.973,.921),churn);
	ALBEDO = mix(pigment,pigment*vec3(.143,.264,.431),evening);
	ALPHA = max(.34*sea,churn);
}
