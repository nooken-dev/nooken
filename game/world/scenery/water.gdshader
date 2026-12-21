shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float evening : hint_range(0.,1.) = 0.;
uniform vec2 precipitation = vec2(.0);
uniform float wave_speed = 1.;
uniform float wave_height = 1.;
uniform vec3 shallow_tint = vec3(.179,.628,.496);
uniform vec3 lagoon_tint = vec3(.033,.464,.449);
uniform vec3 deep_tint = vec3(.013,.264,.401);
uniform vec3 horizon_tint = vec3(.191,.473,.621);
uniform vec3 foam_color = vec3(.85,.971,.876);
#include "res://world/regions/lagoon.gdshaderinc"
#include "res://world/regions/reflections.gdshaderinc"
varying vec2 world;
float seed(vec2 p) {
	vec3 q = fract(p.xyx*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float swell(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(seed(i),seed(i+vec2(1.,0.)),f.x),
		mix(seed(i+vec2(0.,1.)),seed(i+vec2(1.)),f.x),f.y);
}

float sparkle(vec2 p, float t) {
	vec2 id = floor(p);
	float k = seed(id);
	vec2 delta = abs(fract(p)-.5 + .51*(fract(k*vec2(43.17,139.33))-.5));
	float pulse = smoothstep(.77,1.,sin(t*1.32 + k*31.));
	float shape = delta.x * delta.y * 87. + length(delta)*3.23;
	return (1.-smoothstep(.35,.74,shape))*pulse*step(.64,k);
}

float droplets(vec2 p) {
	vec2 cell = floor(p);
	float id = seed(cell);
	float age = fract(TIME*(.887+.513*id)+id*72.612);
	float radius = .032+.328*sqrt(age);
	vec2 q = fract(p)-.5 + .158*(fract(id*vec2(4.72,37.1))-.5);
	float edge = abs(length(q)-radius);
	float wave = 1.-smoothstep(.004,.049,edge);
	return wave*(1.-smoothstep(.13,.9,age))*smoothstep(.18,.514,id);
}

void vertex() {
	world = VERTEX.xz;
	float rolling = sin(TIME*wave_speed*1.42 + dot(world,vec2(.41,.69)));
	VERTEX.y += wave_height*(.047*rolling + .014*sin(TIME*wave_speed*.67+world.x*.83));
}

void fragment() {
	vec2 water = world;
	float t = TIME*wave_speed*.81;
	float wide = swell(water*.33 + t*vec2(.043,-.08));
	float fringe = swell(water*vec2(1.21,1.61)+ t*vec2(.091,.124));
	float wave = swell(water*vec2(1.62,9.1)+t*vec2(.23,.3)+wide*.68);
	float glint = smoothstep(.716,.89,wave) * smoothstep(.31,.64,fringe);
	float crest = .34*wide + .66*fringe;
	float distance_out = UV.x + .31*(crest-.5);
	float shore = distance_out - .137*sin(t*1.67 + dot(water,vec2(.8,.34)));
	vec3 coastal = mix(shallow_tint,lagoon_tint,smoothstep(.18,2.77,distance_out));
	vec3 sea = mix(coastal,deep_tint,smoothstep(1.82,11.6,distance_out + 2.49*wide));
	sea = region_water(sea,distance_out,wide,water,t);
	float far_fade = smoothstep(9.,67.,distance_out);
	sea = mix(sea,horizon_tint,far_fade);
	sea += vec3(.021,.036,.043)*(crest-.37);
	float warmth = .0;
	if (harbour_reflections) {
		warmth = reflected_harbour(sea,water,CAMERA_POSITION_WORLD,vec3(wide,fringe,wave),t);
	}
	sea += vec3(.124,.156,.14)*glint;
	float foam = (1.-smoothstep(.19,.235,shore))*.82;
	float second = smoothstep(.34,.46,fringe) * (1.-smoothstep(.023,.082,abs(shore-.48-.16*wide)));
	float lace = smoothstep(.29,.96,wave) * (1.-smoothstep(.076,.26,abs(shore-.71)));
	foam = max(foam,max(second,lace)*.75);
	float gleam = sparkle(water*vec2(.773,1.674),t);
	sea = mix(sea,foam_color,foam);
	float weather = precipitation.x+precipitation.y;
	if (weather>.0) {
		float fade = 1.-smoothstep(.017,.114,length(fwidth(water)));
		float ring = droplets(water*1.729)*fade;
		sea *= mix(vec3(1.),vec3(.77,.842,.957),weather);
		sea += vec3(.338,.476,.539)*precipitation.x*ring*(1.-foam);
		gleam *= 1.-weather*.9;
	}
	ALBEDO = sea;
	EMISSION = sea*.129*(1.-evening*.74) + vec3(.93,.979,1.)*gleam*(1.8-evening*1.48);
	EMISSION += vec3(1.,.463,.129)*warmth*.64*evening*evening*(1.-foam);
	if (region_id==4) {
		EMISSION += vec3(.034,.366,.504)*pow(evening,2.)*foam*(.53+.92*fringe);
	}
	ROUGHNESS = .379 + foam*.52;
	SPECULAR = .16;
}
