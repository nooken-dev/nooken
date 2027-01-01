shader_type spatial;
render_mode vertex_lighting, diffuse_lambert, specular_disabled;

uniform float evening : hint_range(0.,1.) = 0.;
uniform vec2 precipitation = vec2(.0);
uniform float wave_speed = 1.;
uniform float wave_height = 1.;
uniform bool still_water_effects = false;
uniform float shoreline : hint_range(0.,1.) = .5;
uniform float shore_width : hint_range(0.,1.) = .5;
uniform float shore_foam : hint_range(0.,1.) = .5;
#include "res://world/scenery/shore.gdshaderinc"
uniform vec3 shallow_tint = vec3(.068,.516,.398);
uniform vec3 lagoon_tint = vec3(.009,.259,.351);
uniform vec3 deep_tint = vec3(.006,.082,.289);
uniform vec3 horizon_tint = vec3(.064,.195,.433);
uniform vec3 foam_color = vec3(.85,.971,.876);
#include "res://world/regions/lagoon.gdshaderinc"
#include "res://world/regions/reflections.gdshaderinc"
uniform sampler2D strokes : repeat_enable, filter_linear_mipmap;
uniform vec2 sun_bearing = vec2(-.59,.81);
varying vec3 coast;
#include "res://assets/shaders/paint_noise.gdshaderinc"
#ifdef WATER_EFFECTS
#include "res://world/scenery/water_effects.gdshaderinc"
#endif

float sparkle(vec2 p, float t) {
	vec2 id = floor(p);
	float k = paint_seed(id);
	vec2 delta = abs(fract(p)-.5 + .51*(fract(k*vec2(43.17,139.33))-.5));
	float pulse = smoothstep(.77,1.,sin(t*1.32 + k*31.));
	float shape = delta.x * delta.y * 87. + length(delta)*3.23;
	return (1.-smoothstep(.35,.74,shape))*pulse*step(.64,k);
}

float droplets(vec2 p) {
	vec2 cell = floor(p);
	float id = paint_seed(cell);
	float age = fract((still_water_effects ? 0. : TIME)*(.887+.513*id)+id*72.612);
	float radius = .032+.328*sqrt(age);
	vec2 q = fract(p)-.5 + .158*(fract(id*vec2(4.72,37.1))-.5);
	float edge = abs(length(q)-radius);
	float wave = 1.-smoothstep(.004,.049,edge);
	return wave*(1.-smoothstep(.13,.9,age))*smoothstep(.18,.514,id);
}

void vertex() {
	float seconds = still_water_effects ? 0. : TIME*wave_speed;
	float tide = wave_height*wash_height(VERTEX.xz,seconds);
	coast = vec3(VERTEX.xz,UV.x+wash_distance(tide));
#ifdef WATER_EFFECTS
	float level = VERTEX.y;
	if (gerstner_waves > 0.) {
		swell(coast.xy,seconds*2.*swell_speed,UV.x,VERTEX,NORMAL);
	}
	mirror_position = mirror_projection * (MODEL_MATRIX * vec4(VERTEX.x,level,VERTEX.z,1.));
#endif
	VERTEX.y += tide;
}

void fragment() {
	vec2 water = coast.xy;
	float t = still_water_effects ? 0. : TIME*wave_speed*.81;
	// Advect two brush layers in different directions. The reflected sky,
	// shelves and the harbour silhouettes all break on the same strokes.
	vec4 wash = texture(strokes, water*vec2(.054,.087)+t*vec2(.004,-.008));
	vec4 ripples = texture(strokes,water*vec2(.093,.31)+t*vec2(-.014,.037)+wash.ra*.036);
	float wide = wash.r;
	float fringe = wash.a;
	float wave = ripples.a*.64 + ripples.g*.36;
	float crest = .34*wide + .66*fringe;
	float distance_out = UV.x + .31*(crest-.5);
	float shelf = distance_out + 1.82*(wide-.5) + .52*(fringe-.5);
	vec3 coastal = mix(shallow_tint,lagoon_tint,smoothstep(.21,2.94,shelf));
	vec3 sea = mix(coastal,deep_tint,smoothstep(1.56,7.89,shelf+1.12*wide));
	vec3 ray = mat3(INV_VIEW_MATRIX)*(-VIEW);
#ifdef WATER_EFFECTS
	if (caustics > 0.) {
		float light = shelf_light(water,coast.z,ray,t*2.*caustic_speed);
		sea += vec3(.21,.36,.28)*light*caustics;
	} else if (caustics < 0.) {
		sea = region_water(sea,distance_out,water,t);
	}
	if (gerstner_waves > 0.) {
		ray = reflect(ray,normalize(mat3(INV_VIEW_MATRIX)*NORMAL));
	}
#else
	sea = region_water(sea,distance_out,water,t);
#endif
	float far_fade = smoothstep(8.,57.,distance_out);
	sea = mix(sea,horizon_tint,far_fade);
	sea *= .81 + .29*crest + .098*wash.g;
	float sunset = sin(evening*PI);
	float sky = 1.-smoothstep(.03,.54,abs(ray.y)+.19*(wave-.5));
	vec3 reflection = mix(vec3(.113,.284,.616),vec3(.684,.264,.348),sunset);
	sea = mix(sea,reflection,(.08+.43*sky)*sky);
	float alignment = dot(ray.xz,sun_bearing);
	float trail = smoothstep(.917,1.,alignment+.038*(wave-.5));
	float glint = smoothstep(.683,.884,wave)*smoothstep(.36,.75,fringe);
	float warmth = .0;
	float live = 0.;
#ifdef WATER_EFFECTS
	live = planar_reflections;
#endif
	if (harbour_reflections && live < 1.) {
		vec3 base = sea;
		warmth = reflected_harbour(sea,water,CAMERA_POSITION_WORLD,vec3(wide,fringe,wave),t);
		sea = mix(sea,base,live);
		warmth *= 1.-live;
	}
	sea += vec3(.24,.318,.34)*glint;
	// Fake partial transmission on the opaque Tide mesh. Follow the actual
	// waterline, fading towards the meadow's wet pigment at zero depth.
	// Reuse the two moving brush samples for eddies and broken foam.
	float foam = 0.;
	float depth_fade = 1.;
	float pixel = min(.12, fwidth(coast.z));
	if (shoreline > 0. && coast.z < 2.7) {
		float reach = (.36 + 1.72*shore_width)*(.8+.4*shoreline);
		float edge = coast.z + .19*(crest-.5) + .13*(wave-.5);
		float clear = 1.-smoothstep(.0,reach,edge);
		float visibility = clear*min(1.,2.*shoreline);
		vec3 sand = wet_sand(region_id) * vec3(.795,.826,.873);
		sand *= vec3(1.) - vec3(.41,.348,.254)*shoreline;
		sea = mix(sea,sand*(.91+.18*wash.g),visibility);
		depth_fade = 1.-visibility;
		float lip = 1.-smoothstep(.023,.104+pixel,abs(edge-.122-.12*fringe));
		float veil = (1.-smoothstep(.12,.62,edge))*smoothstep(.29,.84,wave);
		float wake = 1.-smoothstep(.02,.098+pixel,abs(edge-.45-.31*wide));
		float lace = lip*(.08+.8*smoothstep(.31,.77,fringe)) + .42*veil
			+ .61*wake*smoothstep(.32,.68,wave);
		float drift = smoothstep(.0,.11,coast.z);
		foam = min(.96,lace*drift*shore_foam*min(2.,shoreline*4.));
	}
	float gleam = sparkle(water*vec2(.599,1.148),t)*(.37+.63*fringe);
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
	float surface = depth_fade * (1.-foam);
	EMISSION = sea*(.094+sky*sunset*.217)*(1.-evening*.74) + vec3(.93,.979,1.)*gleam*(1.8-evening*1.48)*surface;
#ifdef WATER_EFFECTS
	if (planar_reflections > 0.) {
		vec2 slope = NORMAL.xy - VIEW_MATRIX[1].xy;
		vec4 image = plane_light(vec2(fringe,wave)-.5+3.*slope,abs(ray.y));
		float blend = image.a * surface * (1.-.41*weather);
		ALBEDO *= 1.-blend;
		EMISSION += image.rgb*blend;
	}
#endif
	EMISSION += vec3(1.,.463,.129)*warmth*.64*evening*evening*surface;
	if (region_id==4) {
		EMISSION += vec3(.034,.366,.504)*pow(evening,2.)*foam*(.53+.92*fringe);
	}
	EMISSION += vec3(1.6,.951,.457)*sunset*trail*(.069+glint*2.2+.41*wave)*(1.-weather)*surface;
	ROUGHNESS = .53 + foam*.44;
}
