shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform sampler2D contour : filter_linear, repeat_disable;
uniform sampler2D pigment : source_color, filter_linear, repeat_disable;
uniform float density = 1.0;
uniform float depth = 17.5;
uniform vec2 grid = vec2(134.5, 134.5);

void vertex() {
	// Repeat a four metre tuft patch around the viewer. Every vertex of a
	// blade uses the same root, even as a patch moves to the opposite edge.
	vec2 center = floor(CAMERA_POSITION_WORLD.xz * 0.25 + 0.5) * 4.0;
	vec2 root = VERTEX.xz + (MODEL_MATRIX[3].xz + center);
	vec2 uv = (root + vec2(0.0, 10.0)) / grid + 0.5;
	vec4 earth = textureLod(pigment, uv, 0.0);
	vec2 h = textureLod(contour, uv, 0.0).rg;
	float len = length(root - CAMERA_POSITION_WORLD.xz);
	float c = smoothstep(0.22, 0.91, earth.a) * (1.0-smoothstep(depth*0.62,depth,len));
	c *= step(COLOR.a, density);
	float gust = sin(dot(root, vec2(0.81, 0.55)) - TIME * 1.7);
	float breeze = smoothstep(0.0, 1.0, gust);
	float blade = VERTEX.y;
	vec2 drift = vec2(0.085, -0.025) * (breeze + 0.27 * sin(root.y*7.0-TIME*3.2));
	vec2 point = root + UV * c + drift * blade * 3.2 * c;
	VERTEX = vec3(point.x, h.x - 0.042 + c * blade * h.y, point.y);
	VERTEX = VERTEX - MODEL_MATRIX[3].xyz;
	vec3 crown = mix(earth.rgb * vec3(0.99, 1.06, 0.82), vec3(0.87, 0.81, 0.26), COLOR.r*0.73 + breeze*0.12);
	vec3 shade = earth.rgb * vec3(0.48,0.73,0.63);
	COLOR.rgb = mix(shade, crown, smoothstep(0.0,0.26,blade)) * (0.84 + COLOR.g * 0.27);
	NORMAL = vec3(-0.12,0.98,0.035);
}

void fragment() {
	ALBEDO = COLOR.rgb;
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * 0.84 / PI;
}
