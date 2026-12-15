shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform bool butterfly = false;
uniform float evening : hint_range(0.,1.) = 0.;
instance uniform float offset = 0.;

void vertex() {
	if (UV.y > .001) {
		float t = TIME+offset;
		float rate = butterfly ? 19. : 5.9;
		float flap = sin(t*rate);
		float glide = butterfly ? 1. : smoothstep(-.45,.51,sin(t*1.13));
		float angle = butterfly ? .43+.91*flap : .022+.45*flap*glide*sqrt(UV.y);
		angle *= sign(VERTEX.x);
		mat2 bend = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)));
		VERTEX.xy = bend * VERTEX.xy;
		NORMAL.xy = bend * NORMAL.xy;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb*(butterfly ? .19 : .107)*(1.-.87*evening);
	ROUGHNESS = .83;
}
