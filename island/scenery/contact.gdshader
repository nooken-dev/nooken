shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

void fragment() {
	vec2 d = UV*2.-1.;
	ALBEDO = vec3(.009,.026,.016);
	ALPHA = .43*(1.-smoothstep(.02,.93,dot(d,d)));
}
