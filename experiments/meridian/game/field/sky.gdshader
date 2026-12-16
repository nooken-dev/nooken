shader_type sky;
uniform sampler2D painting : source_color, filter_linear_mipmap, repeat_disable;

void sky(){
	// Mirror the painted ends at the sides of the horizon. Cap the dome in
	// deep mineral blue so there is no seam looking straight up or behind.
	float t = atan(EYEDIR.x, -EYEDIR.z);
	float a = asin(clamp(EYEDIR.y, -1.0, 1.0));
	float u = 1.0 - abs(mod(t / PI + 0.361, 2.0) - 1.0);
	vec3 brush = texture(painting, vec2(u, clamp(0.838 - a * 1.76, 0.003, 0.997))).rgb;
	brush = mix(brush, vec3(0.012, 0.118, 0.45), smoothstep(0.37, 0.78, a));
	COLOR = mix(vec3(0.17, 0.48, 0.70), brush, smoothstep(-0.13, -0.03, a));
	COLOR = mix(COLOR,vec3(0.54,0.75,0.85),0.18*(1.0-smoothstep(-0.04,0.25,a)));
}
