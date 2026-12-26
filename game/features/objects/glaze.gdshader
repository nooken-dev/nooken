shader_type spatial;
#include "res://assets/shaders/scenery_lighting.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

// The integer UV cells select materials. Their fractional coordinates can
// carry cable travel, winding position or the printed board's cork grain.
// COLOR holds linear underpaint and contact shading on each moving assembly.
uniform vec4 dyes[21];
uniform sampler2D board_cork : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform float underpaint_floor = 0.;
instance uniform vec3 printer_tether_shift = vec3(0.);
instance uniform int printer_filament_bands = 0;
instance uniform vec3 printer_filament_band_1;
instance uniform vec3 printer_filament_band_2;
instance uniform vec3 printer_filament_band_3;
instance uniform vec3 printer_filament_band_4;
varying vec3 local;
varying vec3 pigment;
varying flat int tint;
varying flat int finish;

void vertex() {
	local = VERTEX;
	tint = clamp(int(UV.x), 0, 20);
	finish = int(UV.y);
	pigment = dyes[tint].rgb * COLOR.rgb;
	if (dot(printer_tether_shift, printer_tether_shift) > 0.) {
		// Each ring and clip stores one position along the cable. Move the whole
		// cross section together so the umbilical keeps its gauge as it flexes.
		float t = clamp((fract(UV.x) - .125) / .75, 0., 1.);
		VERTEX += printer_tether_shift * (1. - t * t * (3. - 2. * t));
		float arch = sin(PI * t);
		VERTEX.y -= length(printer_tether_shift.xz) * .16 * arch * arch;
	}
}

// Stylised irregular cathedrals in the timber, bent around a few knots.
// Coordinates are physical, so the scale stays consistent across pieces.
float timber(vec3 p, int direction) {
	vec3 q = direction == 2 ? p.yxz : (direction == 12 ? p.zyx : p);
	float across = q.z * 0.82 + q.y;
	float bend = sin(q.x * 6.8 + across * 4.7) * 0.009;
	bend += sin(q.x * 17.0 + across * 11.4) * 0.0022;
	vec2 key = fract(vec2(q.x * 1.42, across * 3.2) + vec2(.365, .611)) - .5;
	float knot = dot(key, key);
	float grain = (across + bend) * 106.0 + exp(-knot * 31.0) * 2.7;
	float detail = 1.0 - smoothstep(.6, 2.8, fwidth(grain));
	float beds = sin(grain) * .041 + sin(grain * 1.94 + .46) * .032;
	float ring = smoothstep(.63, .94, sin(grain + sin(grain * .52) * .69));
	return 1.025 + .032 * sin(grain * .34) + (beds - ring * .105) * detail
		- .17 * exp(-knot * 125.0);
}

// Integrate a periodic stripe over the pixel instead of widening a single
// thread at a distance. Once the repeat is subpixel, retain its mean colour.
vec2 stripe(vec2 cell, vec2 footprint, float radius) {
	vec2 half_pixel = max(.5 * footprint, vec2(.005));
	vec2 coverage = clamp((radius + half_pixel - cell) / (2. * half_pixel),
		vec2(0.), min(vec2(1.), radius / half_pixel));
	return mix(coverage, vec2(2. * radius), smoothstep(vec2(.48), vec2(.95), footprint));
}

void fragment() {
	vec3 ink = pigment;
	if (underpaint_floor > 0.) {
		vec3 dye = dyes[tint].rgb;
		ink = clamp(ink, dye * underpaint_floor, dye);
	}
	float shine = .57;
	float polish = .28;
	float metal = .0;
	vec3 light = vec3(0.);
	if (finish == 1 || finish == 2 || finish == 12) {
		ink *= timber(local, finish);
		shine = .48;
	} else if (finish == 3 || finish == 13 || finish == 15 || finish == 16) {
		// Woven cloth and toothy card. Fade the tight warp and weft with
		// distance so nearby upholstery stays soft without distant shimmer.
		vec2 bias = vec2(local.x + local.z * .855, local.y - local.z * .85);
		vec2 thread = bias * 746.0;
		vec2 weave = sin(thread) * (1.0 - smoothstep(vec2(.65), vec2(3.), fwidth(thread)));
		ink *= 1.0 + .049 * (weave.x + weave.y) + .016 * sin(98. * bias.y + sin(bias.x * 23.));
		shine = .91;
		polish = .15;
		if (finish == 15) {
			// A dobby check with a narrow pick-stitch running through each band.
			vec2 squares = vec2(local.x, local.z-.272)*3.18;
			vec2 footprint = fwidth(squares);
			vec2 cell = abs(fract(squares+.5)-.5);
			vec2 bands = stripe(cell,footprint,.137);
			vec2 lines = stripe(cell,footprint,.0185);
			float check = (bands.x+bands.y)*.144 + .193*(lines.x+lines.y-lines.x*lines.y);
			ink = mix(ink,dyes[12].rgb * COLOR.rgb,check);
		}
		if (finish == 16) {
			// The rug is jacquard-woven in a repeated petal and lozenge motif.
			vec2 q = vec2(local.x+local.z, local.x-local.z)*2.08;
			vec2 footprint = fwidth(q);
			float pixel = max(footprint.x, footprint.y);
			vec2 cell = abs(fract(q+.5)-.5);
			float aa = max(.013, .39 * pixel);
			vec2 band = max(vec2(.014), .47 * footprint);
			vec2 bars = smoothstep(.449-band,.449+band,cell);
			float border = max(bars.x,bars.y);
			float petal = 1. - smoothstep(.0965-aa,.0965+aa,length((cell-vec2(.149,.132))*vec2(1.,1.46)));
			float knot = 1. - smoothstep(.0615-aa,.0615+aa,length(cell));
			float hem = max(.005, .25 * pixel);
			float panel = 1. - smoothstep(.013-hem,.013+hem, max(abs(local.x)-1.195,abs(local.z)-.819));
			float motif = mix(.063,.16*border+.23*petal+.65*knot,panel*(1.-smoothstep(.21,.5,pixel)));
			ink = mix(ink,dyes[12].rgb * COLOR.rgb,motif);
		}
		if (finish == 3 || finish == 15 || finish == 16) {
			RIM = .19;
			RIM_TINT = .42;
		}
	} else if (finish == 4 || finish == 8) {
		metal = finish == 4 ? .31 : .47;
		shine = .32;
		polish = .5;
	} else if (finish == 6) {
		light = ink * .85;
		shine = .31;
	} else if (finish == 7 || finish == 11) {
		shine = finish == 7 ? .24 : .355;
		polish = .38;
	} else if (finish == 5) {
		shine = .435;
	} else if (finish == 19) {
		// Fade the fine powder coating before it can alias on a distant plate.
		vec2 grain = local.xz * 1240.;
		vec2 cell = floor(grain);
		float fleck = fract(sin(dot(cell, vec2(127.1,311.7))) * 43758.5453);
		float detail = 1. - smoothstep(.45, 1.5, max(fwidth(grain.x), fwidth(grain.y)));
		ink *= 1. + (fleck - .5) * .24 * detail;
		shine = .77;
		metal = .12;
	} else if (finish == 18) {
		// Slip-glazed roof tiles catch light without a harsh, broad glare.
		shine = .61;
		polish = .18;
		ink *= .997 + .017*sin(local.x*29. + sin(local.z*17.83));
	} else if (finish == 17) {
		// Chalk and sand render. World-size flecks soften at a distance.
		vec2 chips = local.xy * vec2(119.0,137.0);
		vec2 footprint = fwidth(chips);
		float visibility = 1. - smoothstep(.72,2.9,max(footprint.x,footprint.y));
		float grain = sin(chips.x + sin(3.21*chips.y)) * sin(chips.y + .74*sin(chips.x*2.19));
		ink = mix(ink,dyes[5].rgb * COLOR.rgb,.086);
		ink *= 1. + .014 * sin(9.8*local.x+sin(local.y*6.)) + .042*grain*visibility;
		shine = .9;
		polish = .14;
	} else if (finish == 14) {
		// Thin-film interference on the record changes as the viewer circles.
		float phi = atan(local.y, local.x);
		float phase = 3. * phi + 2. * dot(VIEW, NORMAL) + .26 * sin(7. * phi);
		vec3 ribbon = .5 + .5 * cos(phase + vec3(0.,2.094,4.189));
		ink *= .42 + .69 * ribbon;
		metal = .22;
		shine = .29;
		light = ink * .11;
	} else if (finish == 9) {
		shine = .86;
		polish = .17;
	} else if (finish == 21) {
		// The cork uses the fractional coordinates of its finish tile. Keep
		// that same grain when the board is empty and the live canvas sleeps.
		ink *= texture(board_cork, UV - vec2(0., 21.)).rgb;
		shine = .94;
		polish = .12;
	} else if (finish == 20) {
		// This finish uses UV.x for the position across the winding.
		shine = .435;
		if (printer_filament_bands > 0) {
			vec3 bands[4] = {printer_filament_band_1, printer_filament_band_2,
				printer_filament_band_3, printer_filament_band_4};
			int band = min(int(UV.x * float(printer_filament_bands)), printer_filament_bands - 1);
			ink *= bands[band];
		} else {
			ink *= .36;
		}
	}
	if (OUTPUT_IS_SRGB) {
		ink = pow(max(ink, vec3(.0)), vec3(1.0 / 2.2));
	}
	ALBEDO = ink;
	METALLIC = metal;
	SPECULAR = polish;
	ROUGHNESS = shine;
	EMISSION = light;
}
