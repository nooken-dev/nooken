shader_type spatial;

// The second UV set stores azimuth about the face and height in bind space.
// Each iris keeps its shape as the curved lid travels over it.
uniform sampler2D portrait : source_color, filter_linear_mipmap;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D nap : hint_normal, filter_linear_mipmap;
#endif
instance uniform vec2 blink = vec2(0.0);

void fragment() {
	vec3 color = texture(portrait, UV).rgb;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	vec3 surface = texture(nap, UV).rgb;
#endif
	vec2 eye = vec2((abs(UV2.x - .5) - .086) * 17.6, (UV2.y - .278) * 22.0);
	float r = length(eye);
	float shut = clamp(UV2.x < .5 ? blink.x : blink.y, 0.0, 1.0);
	if (r < 1.22 && shut > .001) {
		float seam = .13 - .30 * eye.x * eye.x;
		float edge = seam - 1.42 * (1.0 - shut);
		float gap = min(eye.y - edge, seam + 1.14 * (1.0 - shut) - eye.y);
		float aa = clamp(fwidth(eye.y), .03, .21);
		float mask = (1.0 - smoothstep(.98, 1.22, r)) * smoothstep(.055, .26, shut);
		float lid = (1.0 - smoothstep(-aa, aa, gap)) * mask;
		float lash = (1.0 - smoothstep(.04, .08 + aa, abs(eye.y - edge))) * mask;
		// Let the painted lash read until the moving edge reaches the iris.
		lash *= smoothstep(.22, .53, shut) * (1.0 - smoothstep(.86, 1.13, r));
		vec3 fur = mix(vec3(.071, .033, .052), vec3(.34, .185, .263), smoothstep(-1.0, 1.2, eye.y));
		color = mix(color, fur, lid);
		color = mix(color, vec3(.019, .007, .011), lash);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
		surface = mix(surface, vec3(.5, .5, 1.), lid);
#endif
	}
	float opening = (1.0 - smoothstep(.63, .93, r)) * (1.0 - shut);
	ALBEDO = color;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	NORMAL_MAP = surface;
	NORMAL_MAP_DEPTH = .45;
#endif
	ROUGHNESS = mix(.85, .42, opening);
	SPECULAR = mix(.19, .38, opening);
}
