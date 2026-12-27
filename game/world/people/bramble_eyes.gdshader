shader_type spatial;

// The second UV set stores azimuth about the face and height in bind space.
// Each iris keeps its shape as the curved lid travels over it.
uniform sampler2D portrait : source_color, filter_linear_mipmap;
uniform sampler2D nap : hint_normal, filter_linear_mipmap;
instance uniform vec2 blink = vec2(0.0);

void fragment() {
	vec3 color = texture(portrait, UV).rgb;
	vec3 surface = texture(nap, UV).rgb;
	vec2 eye = vec2((abs(UV2.x - .5) - .086) * 17.6, (UV2.y - .278) * 22.0);
	float r = length(eye);
	float shut = UV2.x < .5 ? blink.x : blink.y;
	if (r < 1.22 && shut > .001) {
		float seam = .13 - .30 * eye.x * eye.x;
		float edge = seam - 1.42 * (1.0 - shut);
		float gap = min(eye.y - edge, seam + 1.14 * (1.0 - shut) - eye.y);
		float aa = clamp(fwidth(eye.y), .03, .21);
		float mask = 1.0 - smoothstep(1.01, 1.22, r);
		float lid = (1.0 - smoothstep(-aa, aa, gap)) * mask;
		float lash = (1.0 - smoothstep(.04, .08 + aa, abs(eye.y - edge))) * mask;
		vec3 fur = mix(vec3(.056, .028, .062), vec3(.33, .19, .30), smoothstep(-1.0, 1.2, eye.y));
		color = mix(color, fur, lid);
		color = mix(color, vec3(.019, .007, .011), lash);
		surface = mix(surface, vec3(.5, .5, 1.), lid);
	}
	float opening = (1.0 - smoothstep(.63, .93, r)) * (1.0 - shut);
	ALBEDO = color;
	NORMAL_MAP = surface;
	NORMAL_MAP_DEPTH = .45;
	ROUGHNESS = mix(.85, .42, opening);
	SPECULAR = mix(.19, .38, opening);
}
