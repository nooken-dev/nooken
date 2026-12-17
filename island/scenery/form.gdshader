shader_type spatial;
#include "res://shaders/scenery_lighting.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 tiles : source_color = vec3(0.12,0.55,0.51);
uniform vec3 plaster : source_color = vec3(1.0,0.94,0.8);
uniform vec3 joinery : source_color = vec3(0.3,0.65,0.6);
uniform vec3 petals : source_color = vec3(1.0);
uniform vec3 fruit : source_color = vec3(1.0);
uniform vec3 leaf_gain = vec3(1.0);
uniform float evening : hint_range(0.,1.) = 0.;
uniform vec2 precipitation = vec2(.0);
#include "res://scenery/form_vertex.gdshaderinc"

float cell(vec2 p) {
	vec3 q = fract(p.xyx*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float soft_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(cell(i),cell(i+vec2(1.,0.)),f.x),
		mix(cell(i+vec2(0.,1.)),cell(i+vec2(1.)),f.x),f.y);
}

void fragment() {
	vec3 p = local_pos;
	vec3 color = COLOR.rgb;
	vec2 q = p.xy + p.z * vec2(.77,-.62);
	float rough = .79;
	float shine = .24;
	float bounce = .045;
	vec3 self_light = vec3(0.);
	if (pigment == 29) {
		// Bark ridges are baked. Keep some reflected sky light under the boughs.
		bounce = .13;
		self_light = color * vec3(.049, .061, .078) * evening;
		shine = .13;
	} else if (pigment >= 1 && pigment <= 3) {
		vec2 grain = pigment == 1 ? vec2(p.x,p.y+p.z) : (pigment == 2 ? vec2(p.y,p.x+p.z) : vec2(p.z,p.x+p.y));
		float warp = soft_noise(grain*vec2(2.2,10.));
		float ring = sin(grain.y*109.+warp*5.8 + sin(grain.x*6.1));
		color *= .982 + .122*(warp-.5) + .042*ring + .013*sin(grain.y*255.+ring);
	} else if (pigment == 4 || pigment == 6 || pigment == 16) {
		color *= pigment == 4 ? tiles : joinery;
		color *= .954 + .10*soft_noise(q*9.);
		rough = pigment == 16 ? .91 : .57;
	} else if (pigment == 5) {
		color *= plaster * (.96+.08*soft_noise(q*15.));
	} else if (pigment == 7) {
		METALLIC = .41;
		rough = .31;
		shine = .61;
		bounce = .19;
	} else if (pigment == 8) {
		float glint = smoothstep(.905,.98,sin((p.x-p.y*.51+p.z)*19.));
		color *= vec3(.76,.931,1.) + .21*glint;
		self_light = mix(color*.22, vec3(1.26,.52,.092), evening);
		rough = .29;
		shine = .37;
	} else if (pigment == 9 || pigment == 19) {
		self_light = vec3(1.,.53,.115)*(.22+evening*1.69);
		rough = .36;
	} else if (pigment == 21) {
		float glow = 1.-smoothstep(.06,1.739,p.y);
		self_light = vec3(.251,.086,.028)*glow*(.49+.51*evening);
	} else if (pigment == 11 || pigment == 17) {
		color *= .88+.14*soft_noise(q*6.)+.066*soft_noise(q*35.);
		if (pigment == 17) {
			float patch = soft_noise(q*3.4);
			float wet = 1.-smoothstep(-.77,-.326,tide_height-patch*.209);
			color *= mix(vec3(.937+patch*.136),vec3(.411,.561,.693),wet);
			rough = .821-wet*.31;
		}
	} else if (pigment == 12 || pigment == 15) {
		vec2 speck = q*vec2(12.,15.);
		float patches = soft_noise(speck);
		color = region_leaves(color*leaf_gain) * (.942+.16*patches);
		bounce = .157;
		rough = .82;
		shine = .135;
	} else if (pigment == 13) {
		color *= fruit;
		rough = .38;
		bounce = .198;
	} else if (pigment == 14) {
		color *= petals;
		bounce = .191;
	}
	// Rain darkens the upper faces. Powder gathers on the ridges and leaves.
	if ((pigment==4 || pigment==11 || pigment==12 || pigment==17) && precipitation.x+precipitation.y>.0) {
		float dust = soft_noise(q*7.42);
		float exposed = smoothstep(.14,.821,facing_up+.294*(dust-.5));
		color *= 1.-precipitation.x*vec3(.23,.151,.086);
		rough -= precipitation.x*exposed*.219;
		color = mix(color,mix(vec3(.633,.817,.906),vec3(.891,.953,.997),dust),precipitation.y*exposed*.91);
	}
	vec3 distance_tint=vec3(.213,.457,.568);
	if (region_id==1) distance_tint=vec3(.189,.557,.603);
	if (region_id==2) distance_tint=vec3(.196,.363,.523);
	if (region_id==3) distance_tint=vec3(.587,.427,.316);
	if (region_id==4) distance_tint=vec3(.254,.392,.487);
	float mist=region_id==4 ? smoothstep(.002,.799,haze)*.953 : haze*.873;
	ALBEDO = mix(color,distance_tint,mist);
	EMISSION = self_light + (color*bounce+vec3(.021,.093,.134)*haze)*(1.-.85*evening);
	ROUGHNESS = rough;
	SPECULAR = shine;
}
