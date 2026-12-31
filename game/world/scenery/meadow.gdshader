shader_type spatial;
#ifdef COMPACT_MEADOW
render_mode vertex_lighting, diffuse_lambert, specular_disabled;
#else
render_mode diffuse_lambert, specular_schlick_ggx;
#endif
#include "res://world/weather/surface.gdshaderinc"
#include "res://assets/shaders/paint_noise.gdshaderinc"
#include "res://world/regions/ground.gdshaderinc"
#include "res://world/scenery/sward.gdshaderinc"
#ifndef COMPACT_MEADOW
#include "res://assets/shaders/ground_detail.gdshaderinc"
#endif

uniform float evening : hint_range(0.,1.) = 0.;
uniform float shoreline = .5;
uniform float shore_width = .5;
uniform float wave_height = 1.;
uniform float wave_speed = 1.;
uniform bool still_water_effects = false;
varying vec2 garden;
varying float wash;

void vertex() {
	garden = VERTEX.xz;
	float seconds = still_water_effects ? 0. : TIME * wave_speed;
	wash = UV.x + wash_distance(wave_height * wash_height(garden, seconds));
}

void fragment() {
	vec3 field = meadow_field(garden);
	vec4 brush = texture(strokes, garden*.311);
	vec3 lawn = meadow_wash(field);
	lawn *= .855 + .18*brush.b + .11*brush.g;
	float boundary = COLOR.a + (brush.g-.5)*.18;
	float verge = smoothstep(.42,.67,boundary);
	// Warm dry grains give way to a darker berm and a narrow wet sheen.
	// Use the water mesh's moving tide so the band follows the same swell.
	float width = mix(.16, 1.27, shore_width);
	float fringe = wash + width * .19 * (brush.g - .5);
	float sand_wet = mix(smoothstep(-.49,-.08,UV.x), smoothstep(-width,-.018,fringe), min(1.,shoreline*2.));
	float sheen = verge * smoothstep(-.45*width,0.,fringe) * shoreline;
	float sand = .873 + .13*brush.a + .09*brush.g + .034*brush.b;
	vec3 beach = mix(vec3(.664,.487,.227),wet_sand(region_id),sand_wet)*sand;
	beach = sand_tone(beach,garden,sand_wet,sand);
	beach *= vec3(1.) - vec3(.41,.348,.254) * sheen;
	lawn = mix(lawn,beach,.28*smoothstep(.15,.5,boundary));
	vec3 color = maple_litter(mix(lawn,beach,verge),garden);
	color *= COLOR.rgb*1.25;
	color = weather_surface(color,garden,1.-verge*.672);
	ALBEDO = color;
	ROUGHNESS = .94-.31*sand_wet-.33*sheen;
#ifdef COMPACT_MEADOW
	ALBEDO *= 1. + .16 * (brush.g + brush.a - 1.);
#else
	SPECULAR = .14+.31*sand_wet;
	vec2 marks = ground_marks(garden);
	FINISH_GROUND(garden, marks.x, marks.y, .39+.61*verge);
#endif
	EMISSION = ALBEDO*.051*(1.-evening*.7);
}
