uniform float gerstner_waves = 0.;
uniform float caustics = -1.;
uniform float swell_speed : hint_range(0.,1.) = .5;
uniform float wave_length : hint_range(0.,1.) = .5;
uniform float caustic_scale : hint_range(0.,1.) = .5;
uniform float caustic_speed : hint_range(0.,1.) = .5;
uniform float planar_reflections = 0.;
uniform sampler2D mirror_map : source_color, repeat_disable, filter_linear;
uniform mat4 mirror_projection;
uniform float mirror_shift = 0.;
varying vec4 mirror_position;

// Add one trochoid and its derivatives in the two mesh directions. A crest
// moves forward as it rises. Shorter waves travel more slowly.
void gerstner(vec2 p, float t, vec2 direction, float wavelength, float height,
		inout vec3 position, inout vec3 dx, inout vec3 dz) {
	float k = TAU / wavelength;
	float phase = k * dot(direction,p) - sqrt(9.81 * k) * t;
	float rise = height * sin(phase);
	float run = height * cos(phase);
	vec2 drift = direction * run;
	position += vec3(drift.x,rise,drift.y);
	vec3 slope = k * vec3(-direction.x*rise,run,-direction.y*rise);
	dx += slope * direction.x;
	dz += slope * direction.y;
}

void swell(vec2 p, float t, float shore, inout vec3 position, inout vec3 up) {
	if (shore <= .12 || shore >= 30.) return;
	// Ease back to the base tide at the pier and under each moored hull
	// so boats keep their painted wakes and the deck stays above the swell.
	float clearance = length(max(abs(p-vec2(0.,24.5))-vec2(2.25,4.5),vec2(0.)));
	for (int i=0; i<5; i++) {
		clearance = min(clearance,distance(p,berths[i].xy)-1.);
	}
	float gain = gerstner_waves * wave_height * smoothstep(.12,3.5,shore) * smoothstep(0.,2.4,clearance);
	// Keep the shortest crest above the mesh sampling limit and fade it
	// earlier as the authored rings get farther apart offshore.
	float spacing = .65 + wave_length*.7;
	float ring = shore / min(1.,spacing);
	vec3 dx = vec3(1.,0.,0.);
	vec3 dz = vec3(0.,0.,1.);
	gerstner(p,t,vec2(.6,.8),10.2*spacing,.106*gain*(1.-smoothstep(11.,30.,ring)),position,dx,dz);
	gerstner(p,t,vec2(-.8,.6),6.8*spacing,.062*gain*(1.-smoothstep(5.,15.,ring)),position,dx,dz);
	gerstner(p,t,vec2(.96,-.28),4.6*spacing,.032*gain*(1.-smoothstep(3.,8.,ring)),position,dx,dz);
	up = normalize(cross(dz,dx));
}

// Approximate the sunlight concentrated on the shallow shelf. Each ripple
// bends rays along its travel direction. Where their projected area (the
// determinant of the two-dimensional mapping) shrinks, a bright line forms.
vec3 refraction_gradient(vec2 p, vec2 d, float k, float phase) {
	return vec3(d.x*d.x,d.x*d.y,d.y*d.y) * sin(k*dot(p,d)+phase);
}

float shelf_light(vec2 p, float shore, vec3 ray, float t) {
	float scale = .5 + caustic_scale;
	float pixel = length(fwidth(p)) / scale;
	float light = (1.-smoothstep(.032,.119,pixel)) * (1.-smoothstep(3.4,8.,shore));
	light *= smoothstep(.04,.78,shore) * (1.-evening) * (1.-.79*(precipitation.x+precipitation.y));
	if (light <= 0.) return 0.;
	float depth = clamp(.49 + shore*.31, .5, 2.3);
	p += depth * (refract(ray,vec3(0.,1.,0.),.75).xz + sun_bearing*.55);
	p /= scale;
	p += .17 * sin(p.yx * vec2(2.85,2.37) + t*vec2(.69,-.82));
	vec3 lens = refraction_gradient(p,vec2(.92,.39),7.4,-1.13*t);
	lens += refraction_gradient(p,vec2(-.28,.96),8.3,.92*t);
	lens += .78*refraction_gradient(p,vec2(.78,-.63),10.9,1.38*t);
	lens += .65*refraction_gradient(p,vec2(-.998,-.063),11.7,.71*t);
	lens *= .71 * min(depth,1.4);
	float area = (1.-lens.x)*(1.-lens.z) - lens.y*lens.y;
	float width = .22 + pixel*5.;
	return light * (.22/width) * (1.-smoothstep(.015,width,abs(area)));
}

vec4 plane_light(vec2 ripple, float incidence) {
	vec2 uv = mirror_position.xy / max(.001,mirror_position.w) * vec2(.5,-.5) + .5;
	if (!still_water_effects) uv += ripple * vec2(.008,.024);
	vec2 edge = min(uv,1.-uv);
	float fade = smoothstep(.0,.027,min(edge.x,edge.y)) * step(.001,mirror_position.w);
	float amount = planar_reflections * fade * (.38+.45*pow(1.-clamp(incidence,.0,1.),3.));
	// Preserve the original overscan and edge fade when the camera skips
	// unsampled rows. Only the final texture coordinates move.
	return vec4(texture(mirror_map,uv-vec2(0.,mirror_shift)).rgb,amount);
}
