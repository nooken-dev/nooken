shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;

#include "res://plugins/external/moon/comet.gdshaderinc"

uniform float elapsed = 0.;
uniform int weather = 0; // Clear, Rain, Snow
uniform bool still = false;
uniform mat3 comet_axes;
uniform vec4 comet;   // position and tangent on the sky at the start of the pass
uniform vec4 passage; // projection, seconds, opacity, colour variation
uniform bool porthole = false;
uniform float port_yaw = 0.0;
uniform sampler2D land : filter_linear_mipmap, repeat_enable;
uniform vec4 approach; // Earth direction and apparent radius during flight
varying vec3 direction;
void vertex() {
    direction = VERTEX;
    if (porthole) {
        direction = vec3(.315+VERTEX.x*.69,.124-VERTEX.z*.69,-1.);
        float c = cos(port_yaw);
        float s = sin(port_yaw);
        direction.xz = mat2(vec2(c,s),vec2(-s,c))*direction.xz;
    }
}

vec3 random_cell(vec2 p) {
    vec3 q = fract(p.xyx*vec3(.1031,.1030,.0973));
    q += dot(q,q.yxz+33.33);
    return fract((q.xxy+q.yzz)*q.zyx);
}

float noise(vec2 p) {
    vec2 id = floor(p);
    vec2 f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(random_cell(id).x,random_cell(id+vec2(1,0)).x,f.x),
               mix(random_cell(id+vec2(0,1)).x,random_cell(id+vec2(1)).x,f.x),f.y);
}

vec3 stars(vec2 p, float density, float power) {
    vec3 key = random_cell(floor(p));
    vec2 local = (fract(p)-.15-.7*key.xy)/max(fwidth(p),vec2(.00001));
    float rare = smoothstep(.955,.998,key.z);
    float size = .65+rare*1.3;
    float d = length(local)/size;
    float core = 1.-smoothstep(.25,1.38,d);
    float glint = max(0.,1.-abs(local.x*local.y)*.68)*max(0.,1.-d*.21);
    float pulse = .81+.19*sin(key.x*290.+elapsed*(1.1+key.y));
    return mix(vec3(.55,.74,1.),vec3(1.,.87,.62),key.x) * pulse * step(density,key.z) *
        power * ((.32+rare)*core+rare*(glint*.6+.23/(1.+d*d)));
}

// Ray against a lit globe. Oceans darken toward the terminator, with
// separate layers for coastal water, wind-bent clouds and the blue limb.
vec3 earth(vec3 bg, vec3 ray) {
    vec3 centre = normalize(approach.w > 0. ? approach.xyz : EARTH);
    vec3 east = normalize(cross(centre,vec3(0,1,0)));
    vec3 north = cross(east,centre);
    float radius = approach.w > 0. ? approach.w : LIMB;
    vec2 q = vec2(dot(ray,east),dot(ray,north))/radius;
    float r = length(q);
    if (r>2.6 || dot(centre,ray)<0.) return bg;
    vec3 halo = vec3(.055,.35,1.);
    bg += halo*(.16*exp(-3.*abs(r-1.))+.95*exp(-21.*abs(r-1.)));
    if (r>1.01) return bg;
    vec3 n = vec3(q,sqrt(max(.0,1.-r*r)));
    float sun = dot(n, normalize(vec3(-.76,.47,.48)));
    vec3 globe = vec3(n.x*.95-n.y*.31,n.x*.31+n.y*.95,n.z);
    vec2 uv = vec2(atan(globe.x,globe.z)/6.283185+.537, .57-asin(clamp(globe.y,-1.,1.))/3.14159);
    vec2 f = uv*vec2(40.,24.);
    float winds = noise(f*.7);
    float detail = noise(f*4.+winds*3.);
    float coast = texture(land,uv+vec2(detail-.5,winds-.5)*.012).r;
    vec3 water = mix(vec3(.013,.10,.45),vec3(.02,.48,.85),.62*winds+.35*coast);
    vec3 fields = mix(vec3(.09,.40,.24),vec3(.76,.62,.28),smoothstep(.46,.87,winds+.2*detail));
    vec3 base = mix(water,fields,smoothstep(.25,.65,coast));
    f.y += sin(f.x*1.8+f.y*.6+winds*5.)*.25;
    float mist = noise(f*vec2(.86,2.6)+winds*2.)*.67+detail*.33;
    vec3 clouds = vec3(1.46);
    vec3 flash = vec3(0.);
    if (weather==1) {
        // Thicken the existing cloud banks. Occasional sheet lightning
        // lights a small patch from within, most visible on the night side.
        base *= vec3(.81,.87,.96);
        mist += .065*winds+.016;
        clouds = mix(vec3(.35,.47,.66),clouds,smoothstep(.61,.86,mist));
        if (!still) {
            float t = porthole ? TIME : elapsed;
            vec3 seed = random_cell(vec2(floor(t/9.),8.));
            float age = mod(t,9.)-2.6-seed.z*2.;
            vec2 offset = q-vec2(.48,-.12)-(seed.xy-.5)*vec2(.42,.66);
            float pulse = smoothstep(0.,.09,age)*(1.-smoothstep(.1,.55,age));
            flash = vec3(.20,.31,.56)*pulse*exp(-dot(offset,offset)*36.);
        }
    } else if (weather==2) {
        // Dust the higher latitudes and the existing land, leaving the
        // coastline and the open ocean visible through the cloud breaks.
        float frost = smoothstep(.34,.87,abs(globe.y)+.23*winds+.15*detail);
        base = mix(base,vec3(.85,1.08,1.25),frost*mix(.17,.85,coast));
        mist += .04*frost;
    }
    float cover = smoothstep(.51,.72,mist)*.93;
    base = mix(base,clouds,cover);
    vec3 day = base*(.06+1.42*max(sun,0.)) + vec3(.004,.02,.08);
    day += flash*cover;
    day += (vec3(.13,.54,1.)+max(0.,sun)*.94)*pow(r,7.)*.79;
    day += vec3(.31,.86,1.68)*smoothstep(.94,1.,r);
    return mix(day,bg,smoothstep(.985,1.01,r));
}

vec3 flyby(vec3 d) {
    vec3 ray = comet_axes*d;
    if (ray.z >= -.05) return vec3(0.);
    vec2 v = ray.xy*(passage.x/-ray.z)-comet.xy;
    float x = -dot(v,comet.zw);
    float y = dot(v,vec2(-comet.w,comet.z));
    if (x<-.14 || x>.87 || abs(y)>.255) return vec3(0.);

    float time = passage.y;
    float back = max(0.,x);
    float r = length(v);
    vec3 ion = plasma(passage.w);
    vec3 dust = sunlit_dust(passage.w);
    // New gas rushes out from the coma. Wave crests and knots propagate
    // downstream at different speeds from the slower dust and ice.
    float born = time-2.15*back;
    float wave = sin(6.*born+back*4.+passage.w*19.);
    float curl = sin(12.*born-16.*back+.9*wave);
    float surge = outburst(born);
    float wake = smoothstep(-.009,.018,x)*(1.-smoothstep(.14,.81,back));
    wake *= smoothstep(.0,.33,born);
    vec2 flow = vec2(5.4*born+wave,y*41.);
    float shear = noise(flow+vec2(.7*curl,.8*time))-.5;
    float axis = y+back*(.032*wave+.012*curl+.046*shear);
    float width = .0023+back*(.012+.012*surge+.008*shear);
    float fork = (.003+.044*back)*sin(5.*born+1.7*wave+shear);
    float branch = .06*back*(.62+.42*curl+shear);
    float spine = exp(-abs(axis)/width);
    float filament = exp(-abs(axis+fork)*1.95/width)+exp(-abs(axis-branch)*2.1/width);
    float packet = 1.+.32*curl+.68*surge;
    vec3 light = ion*wake*(spine*1.25+filament*.68)*packet;
    light += vec3(.18,.09,.66)*wake*exp(-abs(axis)*.32/width);

    // The broader fan billows, forks and thins out as material cools.
    float dust_time = time-back*4.3;
    float bend = y+.35*back*back+back*.048*sin(dust_time*4.+passage.w*9.);
    vec2 eddy = vec2(back*21.-time*5.4,bend*84.);
    float n = noise(eddy+3.*noise(eddy*.61+vec2(0.,time*1.7)));
    float swath = (.004+back*(.078+.045*outburst(dust_time)))*(.58+.65*n);
    float cloud = exp(-abs(bend)/swath);
    float strand = .57+.43*sin(bend*286.+n*6.+back*32.-time*4.);
    light += dust*cloud*(.17+.68*n+strand*.52)*wake*(1.-smoothstep(.12,.65,back));
    // The bow brightens with each jet. Wisps peel off its sunward edge.
    float jet = outburst(time);
    float rim = length(vec2(min(x,.0),y))-.012-.003*wave-.014*jet;
    float shell = exp(-abs(rim)*260.-back*31.);
    float corona = exp(-r*36.)*(.72+.64*jet);
    light += mix(ion,dust,.36+.28*wave)*(corona+shell*(.36+.67*jet));
    float star = exp(-min(abs(v.x),abs(v.y))*980.-r*55.);
    light += vec3(.77,1.,1.2)*(1.4*star+2.55*exp(-r*133.))*(1.+jet);
    light += vec3(2.5,3.2,3.7)*(1.-smoothstep(.002,.009+.003*jet,r));
    return light*passage.z*(1.-smoothstep(.17,.25,abs(y)))*smoothstep(-.14,-.093,x);
}

vec3 starscape(vec3 d, vec2 p) {
    float fog = .66*noise(p)+.25*noise(p*2.7)+.09*noise(p*8.);
    float lane = abs(dot(d,normalize(vec3(-.27,.94,.18)))+(fog-.5)*.33);
    float band = (1.-smoothstep(.0,.38,lane))*fog;
    vec3 sky = vec3(.0016,.003,.014) + vec3(.006,.012,.039)*fog;
    sky += mix(vec3(.073,.033,.145),vec3(.012,.097,.19),noise(p*.33))*band;
    sky += stars(p*6.,.86,.93) + stars(p*16.,.85-band*.2,.35);
    return sky;
}

void fragment() {
    vec3 d = normalize(direction);
    // Blend overlapping stereographic views to avoid a vertical join
    // in the Milky Way or pinching the stars together over either pole.
    vec3 sky = mix(starscape(d,d.xy*12./max(.5,1.-d.z)),
                   starscape(d,d.xy*12./max(.5,1.+d.z)+21.),smoothstep(-.35,.35,d.z));
    if (passage.z>0.) sky += flyby(d);
    ALBEDO = earth(sky,d);
}
