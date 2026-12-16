shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform sampler2D brush : filter_linear_mipmap, repeat_enable;
uniform float structure = 0.0;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world.xz + world.y * vec2(0.51, 0.82);
	vec3 stroke = texture(brush, p * vec2(0.128, 0.226)).rgb;
	vec2 blot = texture(brush, p * 0.036).rg;
	// Large dry sweeps and broken lines of brighter pigment. The canvas
	// repeats in world space and uses mipmaps as it recedes into the valley.
	float paint = 0.91 + 0.12 * stroke.r + 0.1 * stroke.g;
	paint += 0.070 * smoothstep(0.55, 0.61, stroke.r + stroke.b * 0.12);
	paint += 0.06 * smoothstep(0.50, 0.60, blot.x) - 0.13 * (1.0 - smoothstep(0.34, 0.48, blot.y));
	ALBEDO = COLOR.rgb * mix(paint, 1.0, structure * 0.48);
	ROUGHNESS = 1.0;
}

void light(){
	float d = dot(NORMAL, LIGHT);
	float edge = smoothstep(-0.07, 0.20, d);
	float key = 0.43 * edge + 0.56 * max(0.0, d);
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * key / PI;
}
