uniform vec3 tiles : source_color = vec3(0.12,0.55,0.51);
uniform vec3 plaster : source_color = vec3(1.0,0.94,0.8);
uniform vec3 joinery : source_color = vec3(0.3,0.65,0.6);
uniform vec3 petals : source_color = vec3(1.0);
uniform vec3 fruit : source_color = vec3(1.0);
uniform vec3 leaf_gain = vec3(1.0);
uniform float evening : hint_range(0.,1.) = 0.;
uniform vec2 precipitation = vec2(.0);
global uniform float nooken_bloom_emission;

#include "res://assets/shaders/material_effects.gdshaderinc"

void paint_form(vec3 color, out vec3 albedo, out vec3 emission,
		out float roughness, out float specular, inout float metallic) {
	vec3 p = local_pos;
	vec2 q = p.xy + p.z * vec2(.77,-.62);
	float rough = .79;
	float shine = .24;
	float bounce = .045;
	vec3 self_light = vec3(0.);
	if (pigment == 29) {
		// Bark ridges are baked. Keep some reflected sky light under the boughs.
		vec4 bark = texture(strokes,q*vec2(.97,.247));
		color *= .69 + .36*bark.a + .24*bark.g;
		bounce = .096;
		self_light = color * vec3(.049, .061, .078) * evening;
		shine = .13;
	} else if (pigment >= 1 && pigment <= 3) {
		vec2 grain = pigment == 1 ? vec2(p.x,p.y+p.z) : (pigment == 2 ? vec2(p.y,p.x+p.z) : vec2(p.z,p.x+p.y));
		float warp = paint_noise(grain*vec2(2.2,10.));
		float ring = sin(grain.y*109.+warp*5.8 + sin(grain.x*6.1));
		float wood = .982 + .122*(warp-.5) + .042*ring + .013*sin(grain.y*255.+ring);
		color *= mix(1., wood, grain_amount());
	} else if (pigment == 4 || pigment == 6 || pigment == 16) {
		color *= pigment == 4 ? tiles : joinery;
		color *= mix(1., .954 + .10*paint_noise(q*9.), grain_amount());
		rough = pigment == 16 ? .91 : .57;
	} else if (pigment == 5) {
		color *= plaster * mix(1., .96+.08*paint_noise(q*15.), grain_amount());
	} else if (pigment == 7) {
		metallic = .41;
		rough = .31;
		shine = .61;
		bounce = .19;
	} else if (pigment == 8) {
		float glint = smoothstep(.905,.98,sin((p.x-p.y*.51+p.z)*19.));
		color *= vec3(.76,.931,1.) + .21*glint;
		// Brighten only the lit panes and lanterns. The same draw also
		// paints the frame, plaster and reflected daytime glints.
		self_light = mix(color*.22, vec3(1.26,.52,.092)*(1.+5.8*nooken_bloom_emission), evening);
		rough = .29;
		shine = .37;
	} else if (pigment == 9 || pigment == 19) {
		self_light = vec3(1.,.53,.115)*(.22+evening*(1.69+8.*nooken_bloom_emission));
		rough = .36;
	} else if (pigment == 21) {
		float glow = 1.-smoothstep(.06,1.739,p.y);
		self_light = vec3(.251,.086,.028)*glow*(.49+.51*evening);
	} else if (pigment == 11 || pigment == 17) {
		vec4 stone = texture(strokes,q*vec2(.236,.341));
		float plane = smoothstep(.47,.53,facing_up+.22*(stone.g-.5));
		color *= mix(vec3(.61,.681,.854),vec3(1.06,1.042,.97),plane)*(.834+.269*stone.a);
		if (pigment == 17) {
			float patch = paint_noise(q*3.4);
			float wet = 1.-smoothstep(-.77,-.326,tide_height-patch*.209);
			color *= mix(vec3(.937+patch*.136),vec3(.411,.561,.693),wet);
			rough = .821-wet*.31;
		}
	} else if (pigment == 12 || pigment == 15) {
		vec4 dab = texture(strokes,q*vec2(.329,.418));
		float speck = .81*dab.b+.19*dab.a;
		float lit = smoothstep(.19,.70,facing_up+.30*(speck-.5));
		color = region_leaves(color*leaf_gain)*(.604+.808*speck);
		color *= mix(vec3(.79,.866,1.08),vec3(1.2,1.091,.977),lit);
		float transmitted = lit*smoothstep(.47,.82,speck);
		self_light = color*vec3(1.26,.917,.49)*transmitted*(.37+.89*sin(evening*PI))*(1.-evening);
		bounce = .175;
		rough = .93;
		shine = .047;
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
		float dust = paint_noise(q*7.42);
		float exposed = smoothstep(.14,.821,facing_up+.294*(dust-.5));
		color *= 1.-precipitation.x*vec3(.23,.151,.086);
		rough -= precipitation.x*exposed*.219;
		color = mix(color,mix(vec3(.633,.817,.906),vec3(.891,.953,.997),dust),precipitation.y*exposed*.91);
	}
	vec3 distance_tint=vec3(.154,.32,.528);
	if (region_id==1) distance_tint=vec3(.189,.557,.603);
	if (region_id==2) distance_tint=vec3(.196,.363,.523);
	if (region_id==3) distance_tint=vec3(.587,.427,.316);
	if (region_id==4) distance_tint=vec3(.254,.392,.487);
	float mist=region_id==4 ? smoothstep(.002,.799,haze)*.953 : haze*.873;
	albedo = mix(color,distance_tint,mist);
	emission = self_light + (color*bounce+vec3(.021,.093,.134)*haze)*(1.-.85*evening);
	roughness = rough;
	specular = shine;
}
