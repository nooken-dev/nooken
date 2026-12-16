shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D brush : filter_linear_mipmap, repeat_enable;
uniform sampler2D bottom : filter_linear, repeat_disable;
uniform bool evening = false;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Analytical reflection of the arcades. The whole lake is one draw and
// requires no scene-color copy or second camera for the mirrored shore.
float arches(vec2 p, vec3 ray, vec2 ripple) {
	vec2 tangent = vec2(0.980581,0.196116);
	vec2 normal = vec2(-tangent.y,tangent.x);
	vec2 delta = p - vec2(-40.0,-42.0);
	float cross_slope = dot(ray.xz,normal);
	float wall = dot(delta,normal) + (ripple.x-0.5)*0.41;
	float travel = (sign(wall) * 1.54-wall) / (sign(cross_slope) * max(0.0001,abs(cross_slope)) + 0.000001);
	float x = dot(delta+ray.xz*travel, tangent) + (ripple.y-0.5)*1.14;
	float h = -ray.y*travel + (ripple.x-0.5)*1.6;
	float arch = abs(mod(x-4.75,6.915)-3.4575);
	float gap = length(vec2(arch,max(0.0,h-2.33)));
	float body = smoothstep(2.85,2.99,gap);
	float channel = 1.0-smoothstep(0.0,0.05,abs(h-6.4));
	return max(body,channel)*step(0.0,travel)*step(0.0,x)*step(x,46.23)*step(h,6.44);
}

void fragment() {
	vec2 p = world.xz;
	vec3 ray = normalize(world - CAMERA_POSITION_WORLD);
	vec2 warp = texture(brush, p * 0.065 + vec2(-0.017, 0.024) * TIME).rg;
	vec2 swell = texture(brush, p * vec2(0.057,0.14) + vec2(0.031,0.013)*TIME).rg;
	vec2 wave = texture(brush, p * vec2(0.084, 0.52) + vec2(-0.076, 0.019) * TIME + 0.087 * warp).rg;
	vec2 uv = (p + vec2(0.0,10.0)) / 134.5 + 0.5;
	float bed = texture(bottom,uv).r;
	float shore = step(max(abs(uv.x-0.5),abs(uv.y-0.5)),0.494) * smoothstep(-8.73, -6.97, bed);
	float pale = smoothstep(0.37,0.73,warp.y);
	float froth = wave.x*0.72 + wave.y*0.41;
	float foam = smoothstep(0.648,0.694,froth+(warp.x-0.47)*0.29);
	float rim = 1.0 - smoothstep(0.03,0.27,-ray.y);
	vec3 glaze = mix(vec3(0.005,0.152,0.231),vec3(0.008,0.44,0.48),swell.x*0.66+warp.x*0.34);
	glaze = mix(glaze,vec3(0.09,0.39,0.59),rim * 0.73);
	glaze = mix(glaze,vec3(0.14,0.73,0.64),shore*0.91);
	float echo = arches(p,ray,wave);
	glaze = mix(glaze,vec3(0.085,0.213,0.265),0.74*echo);
	glaze += 0.08*smoothstep(0.54,0.69,wave.y);
	float spark = max(foam*(0.21+0.81*pale),smoothstep(0.83,0.98,shore*0.79+wave.x*0.34));
	ALBEDO = mix(glaze,vec3(0.92,0.99,0.95),spark);
	if (evening) {
		vec3 low = vec3(0.003,0.014,0.076);
		vec3 high = vec3(0.068,0.158,0.39);
		vec3 color = mix(low,high,0.28*swell.x+0.52*warp.x+0.16*rim);
		color += 0.67*glaze*vec3(0.10,0.16,0.27);
		color = mix(color, vec3(0.005,0.021,0.068),0.76*echo);
		color += mix(vec3(0.15,0.21,0.32),vec3(0.91,0.37,0.14),pale*rim) * spark;
		// Broken streaks in line with the row of lamps along the stone deck.
		vec2 tangent = vec2(0.980581,0.196116);
		vec2 d = p - vec2(-40.0,-42.0);
		vec2 normal = vec2(-tangent.y,tangent.x);
		float k = dot(ray.xz,normal);
		float travel = (sign(dot(d,normal))*1.61-dot(d,normal))/(sign(k)*max(0.001,abs(k))+0.000001);
		float span = dot(d+ray.xz*travel,tangent);
		float gap = abs(mod(span-4.75+3.4575,6.915)-3.4575+(wave.r-0.5)*0.98);
		float depth_delta = abs(ray.y*travel+7.11+(warp.x-0.5)*2.6);
		float reflection = (1.0-smoothstep(0.0,0.38,gap))*(1.0-smoothstep(0.2,4.5,depth_delta));
		color += vec3(0.96,0.29,0.056)*reflection*step(0.0,travel)*step(4.0,span)*step(span,47.0)*smoothstep(0.38,0.61,wave.y);
		ALBEDO = color;
	}
}
