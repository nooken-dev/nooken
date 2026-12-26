shader_type spatial;
#include "res://assets/shaders/scenery_lighting.gdshaderinc"
render_mode diffuse_burley, specular_disabled;
#include "res://world/weather/surface.gdshaderinc"

uniform float evening : hint_range(0.,1.) = 0.;
varying vec2 garden;
#include "res://assets/shaders/paint_noise.gdshaderinc"

#include "res://world/regions/ground.gdshaderinc"

// Little rounded triangular leaves. Each is an arc on the end of a narrow wedge.
float leaf(vec2 p) {
	float d = max(abs(p.x)*1.69 - p.y-.055, length(p)-.185);
	float blur = clamp(fwidth(d)*.58,.005,.17);
	return 1.-smoothstep(-blur,blur,d);
}

vec3 tapestry(vec2 p) {
	float moss = .53*paint_noise(p*.42) + .29*paint_noise(p*1.76) + .18*paint_noise(p*5.03);
	float fleck = paint_noise(p*20.);
	vec3 green = mix(vec3(.108,.314,.077),vec3(.251,.464,.074),smoothstep(.15,.85,moss));
	green = grass_tone(green,smoothstep(.15,.85,moss));
	green += (fleck-.48)*vec3(.016,.023,.005);
	vec2 field = mat2(vec2(.92,.394),vec2(-.394,.92))*p*2.63;
	vec2 cell = floor(field);
	float rand = paint_seed(cell);
	vec2 center = vec2(fract(rand*13.786),fract(rand*24.344));
	vec2 local = fract(field)-.5 + .32*(center-.5);
	vec2 twist = normalize(center-.49);
	vec2 sprig = mat2(twist,vec2(-twist.y,twist.x)) * local;
	float primary = leaf(sprig);
	float side = leaf(mat2(vec2(.4,-1.4),vec2(1.4,.4))*sprig);
	float trio = leaf(mat2(vec2(.23,1.24),vec2(-1.24,.23))*sprig);
	float imprint = max(primary,max(side*step(.84,rand),trio*step(.93,rand)));
	float faded = 1.-smoothstep(.07,.32,length(fwidth(field)));
	green *= 1. + (step(.37,rand)*.204-.084)*imprint*faded;
	return green;
}

void vertex() {
	garden = VERTEX.xz;
}

void fragment() {
	vec3 lawn = tapestry(garden);
	float boundary = COLOR.a + (paint_noise(garden*7.)-.5)*.22;
	float verge = smoothstep(.47,.64,boundary);
	float sand_wet = smoothstep(-.49,-.08,UV.x + .05*sin(TIME*1.53 + garden.x*.68));
	float sand = .94 + .09*paint_noise(garden*9.) + .036*paint_noise(garden*41.);
	vec3 beach = mix(vec3(.76,.559,.281),vec3(.56,.367,.153),sand_wet)*sand;
	lawn *= 1.-.31*smoothstep(.04,.42,boundary);
	beach = sand_tone(beach,garden,sand_wet,sand);
	vec3 color = maple_litter(mix(lawn,beach,verge),garden);
	color *= COLOR.rgb*1.25;
	color = weather_surface(color,garden,1.-verge*.672);
	ALBEDO = color;
	EMISSION = color*.063*(1.-evening*.7);
	ROUGHNESS = .94-.31*sand_wet;
}
