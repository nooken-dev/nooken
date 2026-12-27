shader_type spatial;
render_mode vertex_lighting, diffuse_lambert, specular_disabled;
#include "res://world/weather/surface.gdshaderinc"
#include "res://assets/shaders/paint_noise.gdshaderinc"
#include "res://world/regions/ground.gdshaderinc"
#include "res://world/scenery/sward.gdshaderinc"

uniform float evening : hint_range(0.,1.) = 0.;
varying vec2 garden;

void vertex() {
	garden = VERTEX.xz;
}

void fragment() {
	vec3 field = meadow_field(garden);
	vec4 brush = texture(strokes, garden*.311);
	vec3 lawn = meadow_wash(field);
	lawn *= .855 + .18*brush.b + .11*brush.g;
	float boundary = COLOR.a + (brush.g-.5)*.18;
	float verge = smoothstep(.42,.67,boundary);
	float sand_wet = smoothstep(-.49,-.08,UV.x + .05*sin(TIME*1.53 + garden.x*.68));
	float sand = .873 + .13*brush.a + .09*brush.g + .034*brush.b;
	vec3 beach = mix(vec3(.664,.487,.227),vec3(.397,.269,.146),sand_wet)*sand;
	beach = sand_tone(beach,garden,sand_wet,sand);
	lawn = mix(lawn,beach,.28*smoothstep(.15,.5,boundary));
	vec3 color = maple_litter(mix(lawn,beach,verge),garden);
	color *= COLOR.rgb*1.25;
	color = weather_surface(color,garden,1.-verge*.672);
	ALBEDO = color;
	EMISSION = color*.051*(1.-evening*.7);
	ROUGHNESS = .94-.31*sand_wet;
}
