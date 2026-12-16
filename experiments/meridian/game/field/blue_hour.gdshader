shader_type sky;
uniform sampler2D painting : source_color, filter_linear_mipmap, repeat_disable;

void sky() {
	vec3 ray = EYEDIR;
	float azimuth = atan(ray.x, -ray.z);
	float a = asin(clamp(ray.y,-1.0,1.0));
	float u = 1.0 - abs(mod(azimuth / PI + 0.361, 2.0) - 1.0);
	vec3 wash = texture(painting, vec2(u,clamp(0.838 - a * 1.76,0.003,0.997))).rgb;
	wash = mix(wash,vec3(0.001,0.004,0.028),smoothstep(0.37,0.67,a));
	wash = mix(vec3(0.015,0.049,0.139),wash,smoothstep(-0.13,-0.03,a));
	// A crescent bounded by two spherical caps, with a faint earthlit limb.
	vec3 p = ray-normalize(vec3(-0.155,0.268,-1.0));
	float r = length(p);
	float limb = 1.0-smoothstep(0.019,0.021,r);
	float light = smoothstep(0.018,0.020,length(p-vec3(0.009,0.007,0.0007)));
	wash += vec3(0.09,0.094,0.157)*exp(-r*22.0);
	wash = mix(wash,vec3(1.15,0.81,0.48),limb*(light*0.966+0.034));
	COLOR = wash;
}
