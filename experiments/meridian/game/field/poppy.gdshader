shader_type spatial;
render_mode cull_disabled, specular_disabled;

void vertex() {
	float phase = (VERTEX.x * 0.81 + VERTEX.z * 0.55) - TIME * 1.7;
	float gust = smoothstep(-0.1,1.0,sin(phase));
	VERTEX.x += (0.089 * gust + 0.018 * sin(TIME*3.9+phase*2.0))*UV.y;
	VERTEX.z -= gust*UV.y*0.046;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb * 0.13;
}
void light(){
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.5 + 0.34 * dot(NORMAL,LIGHT)) / PI;
}
