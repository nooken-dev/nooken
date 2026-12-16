shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled, shadows_disabled;
varying float bulb;
varying float intensity;

void vertex() {
	vec3 position = MODEL_MATRIX[3].xyz;
	bulb = INSTANCE_CUSTOM.y;
	float t = TIME * 0.68 + INSTANCE_CUSTOM.z;
	float size = INSTANCE_CUSTOM.x;
	intensity = 1.0;
	if (bulb < 0.5) {
		position += vec3(0.43*sin(t),0.24*sin(t*1.9),0.32*cos(t*1.21));
		float d = length(CAMERA_POSITION_WORLD-position);
		intensity = smoothstep(0.3,1.0,sin(t*1.35)) * smoothstep(0.8,3.2,d) * (1.0-smoothstep(11.0,31.0,d));
	} else {
		intensity = smoothstep(0.4,1.6,length(CAMERA_POSITION_WORLD-position));
	}
	vec4 center = VIEW_MATRIX * vec4(position,1.0);
	center.xy += VERTEX.xy * size;
	POSITION = PROJECTION_MATRIX * center;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float halo = exp(-5.1*r) * (1.0-smoothstep(0.60,1.0,r));
	float core = 1.0-smoothstep(0.036,0.11,r);
	vec3 radiance = vec3(0.92,0.35,0.055) * halo;
	radiance += vec3(1.2,0.89,0.35) * core;
	ALBEDO = radiance;
	ALPHA = intensity;
}
