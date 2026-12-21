shader_type spatial;

// Original "Puffin Bay" prints. The same view lives quietly on the idle
// displays. Their material can be replaced directly by a video or photo.
uniform float aspect;
uniform int scene;
uniform bool paper;

float fill(float d, float stroke) {
	return 1.0 - smoothstep(-stroke, stroke, d);
}

float cloud(vec2 p) {
	float a = length(p) - .053;
	float b = length(p - vec2(.047, .015)) - .034;
	float c = length(p - vec2(-.053, .021)) - .028;
	return max(min(a,min(b,c)),p.y-.029);
}

float pane(vec2 p, vec2 size, float r) {
	vec2 d = abs(p) - size + r;
	return length(max(d, vec2(0.0))) + min(max(d.x,d.y),0.) - r;
}

vec3 lighthouse(vec2 p, float edge, float t) {
	bool late = scene == 1;
	vec3 sky = late ? vec3(.96,.42,.41) : vec3(.18,.67,.87);
	vec3 sun = late ? vec3(1.,.943,.67) : vec3(1.,.89,.55);
	vec3 glow = late ? vec3(1.,.806,.53) : vec3(.84,.94,.88);
	vec3 bay = late ? vec3(.30,.36,.65) : vec3(.063,.50,.69);
	vec3 cream = vec3(1.,.979,.868);
	vec3 picture = mix(sky, glow, smoothstep(-.11,.59,p.y));
	vec2 q = p * vec2(aspect,1.);
	vec2 centre = vec2(aspect*.68,.282);
	float radius = length(q - centre);
	picture = mix(picture, sun, .245 * (1.0 - smoothstep(.12,.21,radius)));
	picture = mix(picture, sun, fill(radius-.133,edge));
	float drift = sin(t*.14)*.035;
	float clouds = cloud((q - vec2(aspect*.209+drift,.202))*.72);
	clouds = min(clouds, cloud((q - vec2(aspect*.327+drift,.245))*1.3));
	clouds = min(clouds, cloud((q - vec2(aspect*.825-drift,.348))*.84));
	picture = mix(picture, cream, .92*fill(clouds,edge));
	// Four rounded bands of islands layer towards the viewer.
	float hill = .502 + sin(p.x*8.0-.57)*.04 + sin(p.x*19.1-.46)*.029;
	picture = mix(picture, late?vec3(.72,.51,.605):vec3(.357,.754,.77), fill(hill-p.y,edge));
	hill = .559 + sin(p.x*12.1-1.1)*.064 + sin(p.x*14.7+2.15)*.046;
	picture = mix(picture, late?vec3(.58,.43,.57):vec3(.249,.652,.662), fill(hill-p.y,edge));
	picture = mix(picture, mix(glow, bay, smoothstep(.49,.944,p.y)), fill(.553-p.y,edge));
	for (int i=0;i<5;i++) {
		float f = float(i);
		float y = .596 + f*.061;
		vec2 sparkle = q - vec2(centre.x+.042*sin(f*4.3+t*.687),y);
		picture = mix(picture,sun, .88*fill(pane(sparkle,vec2(.119-f*.014,.007),.007),edge));
	}
	// Red-roofed harbour light with a tapered, striped ceramic tower.
	vec2 light = q - vec2(aspect*.196,.474);
	float tower = max(abs(light.y)-.126, abs(light.x)-(.037 + light.y*.083));
	vec3 stripe = vec3(.883,.272,.26);
	picture = mix(picture, abs(light.y)<.033?stripe:cream,fill(tower,edge));
	picture = mix(picture, vec3(.152,.304,.398),fill(pane(light+vec2(0,.127),vec2(.043,.029),.006),edge));
	picture = mix(picture, sun,fill(pane(light+vec2(0,.129),vec2(.021,.016),.002),edge));
	float roof = max(light.y+.153, abs(light.x)-(light.y+.207));
	picture = mix(picture,stripe,fill(roof,edge));
	hill = .563 + p.x*.219 + .016*sin(p.x*24.) + smoothstep(.29,.36,p.x)*.277;
	picture = mix(picture, late?vec3(.44,.296,.51):vec3(.166,.535,.473),fill(hill-p.y,edge));
	hill = .828 - smoothstep(.72,1.015,p.x)*.172 + sin(p.x*12.1)*.057;
	picture = mix(picture, late?vec3(.274,.244,.43):vec3(.129,.411,.424),fill(hill+.067-p.y,edge));
	// A pair of gulls.
	for (int i=0;i<2;i++) {
		vec2 bird = (q - vec2(aspect*.41+.102*float(i),.324-.081*float(i))) * (1.+float(i)*.28);
		float line = abs(bird.y+.024-.012*cos(abs(bird.x)*81.))-.0055;
		picture = mix(picture,vec3(.19,.25,.31),fill(max(abs(bird.x)-.043,line),edge));
	}
	return picture;
}

float oval(vec2 p, vec2 centre, vec2 radii, float angle) {
	vec2 a = p - centre;
	vec2 q = vec2(a.x*cos(angle)+a.y*sin(angle),a.y*cos(angle)-a.x*sin(angle));
	return (length(q/radii)-1.)*min(radii.x,radii.y);
}

vec3 puffin(vec2 uv, float edge) {
	vec2 p = (uv-.5)*vec2(aspect,1.)+.5;
	vec3 red = vec3(.968,.307,.19);
	vec3 saffron = vec3(1.,.679,.212);
	vec3 navy = vec3(.124,.203,.273);
	vec3 cream = vec3(1.,.969,.826);
	vec3 pic = mix(vec3(.375,.784,.862),vec3(.955,.925,.761),smoothstep(-.13,.616,p.y));
	pic = mix(pic,vec3(1.,.854,.439),fill(length(p-vec2(.826,.213))-.124,edge));
	pic = mix(pic,cream,fill(cloud((p-vec2(.113,.265))*.68),edge));
	float shore = .552 + .041*sin(8.3*p.x) + .027*sin(14.*p.x);
	pic = mix(pic,vec3(.361,.689,.678),fill(shore-p.y,edge));
	pic = mix(pic,vec3(.168,.611,.754),fill(.641-p.y,edge));
	float wake = pane(p-vec2(.844,.707),vec2(.11,.011),.009);
	wake = min(wake,pane(p-vec2(.896,.759),vec2(.062,.01),.009));
	wake = min(wake,pane(p-vec2(.06,.727),vec2(.049,.011),.01));
	pic = mix(pic,cream,fill(wake,edge)*.8);
	// A puffin at the lookout. Dark mantle, cream cheek and two-tone bill.
	float rock = .943+.035*sin(p.x*8.6)-.068*sin(p.x*3.7);
	pic = mix(pic,vec3(.219,.421,.372),fill(rock-p.y,edge));
	float feet = min(oval(p,vec2(.378,.912),vec2(.122,.038),-.04),
					 oval(p,vec2(.593,.897),vec2(.104,.033),.11));
	pic = mix(pic,red,fill(feet,edge));
	float back = oval(p,vec2(.431,.665),vec2(.249,.264),.058);
	float head = length(p-vec2(.436,.375))-.247;
	pic = mix(pic,navy,fill(min(back,head),edge));
	float bib = oval(p,vec2(.496,.654),vec2(.181,.241),-.154);
	float cheek = oval(p,vec2(.49,.421),vec2(.177,.179),-.15);
	pic = mix(pic,cream,fill(min(bib,cheek),edge));
	float wing = oval(p,vec2(.265,.694),vec2(.122,.213),.493);
	pic = mix(pic,vec3(.183,.286,.359),fill(wing,edge));
	float feather = oval(p,vec2(.212,.719),vec2(.014,.075),.46);
	feather = min(feather,oval(p,vec2(.269,.692),vec2(.015,.088),.46));
	pic = mix(pic,vec3(.274,.408,.465),fill(feather,edge));
	float bill = oval(p,vec2(.593,.544),vec2(.271,.165),.031);
	bill = max(bill,max(.59-p.x,p.y-.533+(p.x-.61)*.057));
	float band = p.x+.06*sin((p.y-.379)*15.);
	vec3 beak = mix(navy,saffron,smoothstep(.67-edge,.67+edge,band));
	beak = mix(beak,red,smoothstep(.715-edge,.715+edge,band));
	pic = mix(pic,beak,fill(bill,edge));
	pic = mix(pic,saffron,fill(length(p-vec2(.61,.511))-.046,edge));
	pic = mix(pic,navy,fill(length(p-vec2(.51,.371))-.048,edge));
	pic = mix(pic,vec3(1.),fill(length(p-vec2(.523,.355))-.014,edge));
	pic = mix(pic,vec3(1.,.629,.506),fill(oval(p,vec2(.406,.464),vec2(.046,.022),-.01),edge));
	return pic;
}

float pine(vec2 p, vec2 foot, float h) {
	vec2 q = (p-foot)/h;
	float branch = .248*(1.+q.y)+.037*fract(clamp(q.y,-1.,0.)*3.);
	return max(max(q.y,-1.-q.y),abs(q.x)-branch)*h;
}

vec3 mountain_lake(vec2 p, float edge, bool evening) {
	vec3 sky = evening ? vec3(.405,.389,.742) : vec3(.376,.738,.836);
	vec3 sun = evening ? vec3(1.,.844,.619) : vec3(1.,.799,.409);
	vec3 horizon = evening ? vec3(1.,.616,.462) : vec3(.992,.942,.768);
	vec3 cream = vec3(1.,.977,.826);
	vec3 lake = evening ? vec3(.277,.321,.585) : vec3(.097,.582,.738);
	vec3 deep = evening ? vec3(.158,.189,.357) : vec3(.131,.352,.358);
	vec3 pic = mix(sky,horizon,smoothstep(-.123,.565,p.y));
	pic = mix(pic,sun,fill(length((p-vec2(.231,.239))*vec2(aspect,1.))-.124,edge));
	float ridge = .142+abs(p.x-.445)*.91;
	ridge = min(ridge,.188+abs(p.x-.86)*1.124);
	pic = mix(pic,mix(sky,deep,.32),fill(ridge-p.y,edge));
	float peak = .087+abs(p.x-.637)*1.217+.016*sin(p.x*35.);
	vec3 face = mix(sky,deep,p.x<.636?.516:.709);
	float snow = .239+.026*sin(41.*p.x)+.017*cos(78.*p.x);
	face = mix(cream,face, smoothstep(snow-edge,snow+edge,p.y));
	pic = mix(pic,face,fill(peak-p.y,edge));
	float hill = .524+.083*sin(p.x*12.4-1.7)+.021*sin(p.x*25.);
	pic = mix(pic,mix(sky,deep,.71),fill(hill-p.y,edge));
	pic = mix(pic,mix(horizon,lake,smoothstep(.489,.799,p.y)),fill(.564-p.y,edge));
	// A distant boat, drawn in four layers of block-print colour.
	vec2 sail = (p-vec2(.561,.749))*vec2(aspect,1.);
	pic = mix(pic,deep,fill(pane(sail+vec2(0.,.138),vec2(.006,.139),.002),edge));
	float canvas = max(max(sail.y+.038,.012-sail.x),sail.x-(sail.y+.257)*.537);
	canvas = min(canvas,max(max(sail.y+.038,sail.x+.012),-sail.x-(sail.y+.204)*.568));
	pic = mix(pic,cream,fill(canvas,edge));
	float hull = max(abs(sail.y)-.026,abs(sail.x)+sail.y*.716-.123);
	pic = mix(pic,vec3(.918,.323,.197),fill(hull,edge));
	pic = mix(pic,cream,fill(pane(sail-vec2(.034,.043),vec2(.141,.006),.005),edge)*.81);
	float bank = .838+.093*sin(p.x*6.489-.963);
	bank = min(bank, .937-.253*smoothstep(.71,1.,p.x));
	bank = min(bank-p.y,pine(p,vec2(.105,.901),.561));
	bank = min(bank,pine(p,vec2(.235,.901),.332));
	bank = min(bank,pine(p,vec2(.911,.787),.377));
	bank = min(bank,pine(p,vec2(.827,.911),.284));
	// Combine the ridge and the conifers in signed-distance space.
	pic = mix(pic,deep,fill(bank,edge));
	return pic;
}

void fragment() {
	vec2 p = UV;
	float edge = max(fwidth(p.y),.001)*.64;
	vec3 picture;
	if (scene == 2) {
		// Standby symbol. No simulated print progress or invented readings.
		vec2 a = p - vec2(.5);
		a.x *= aspect;
		picture = mix(vec3(.069,.137,.196), vec3(.092,.283,.317), p.y);
		vec3 mint = vec3(.46,.932,.79);
		float shape = max(abs(a.x)*.548 + abs(a.y),abs(a.x)*1.087) - .313;
		float seam = min(abs(a.y+abs(a.x)*.548),max(-a.y,abs(a.x)));
		picture = mix(picture,mint,fill(max(shape,seam-.014),edge));
		picture = mix(picture,mint,fill(abs(shape)-.014,edge));
	}
	else if (scene == 3) {
		vec2 a = (p - vec2(.5,.764))*vec2(aspect,1.);
		float wave = abs(length(a)-.266);
		wave = min(wave,abs(length(a)-.421));
		wave = min(wave,abs(length(a)-.576));
		float icon = min(length(a)-.076,max(wave-.041,.788*abs(a.x)+a.y));
		picture = mix(vec3(.109,.184,.245),vec3(.102,.404,.39),p.y);
		picture = mix(picture,vec3(.725,.995,.832),fill(icon,edge));
	}
	else if (scene == 4) {
		picture = puffin(p, edge);
	}
	else if (scene == 5 || scene == 6) {
		picture = mountain_lake(p, edge, scene == 6);
	}
	else {
		picture = lighthouse(p, edge, TIME);
	}
	vec3 tint = OUTPUT_IS_SRGB ? picture : pow(picture, vec3(2.2));
	ALBEDO = tint * (paper ? .99 : .118);
	EMISSION = tint * (paper ? .05 : .89);
	SPECULAR = paper ? .11 : .17;
	ROUGHNESS = paper ? .88 : .37;
}
