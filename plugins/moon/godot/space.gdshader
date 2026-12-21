shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;

uniform float elapsed = 0.;
uniform bool porthole = false;
uniform float port_yaw = 0.0;
uniform sampler2D land : filter_linear_mipmap, repeat_enable;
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
    vec3 centre = normalize(vec3(.315,.124,-1.));
    vec3 east = normalize(cross(centre,vec3(0,1,0)));
    vec3 north = cross(east,centre);
    vec2 q = vec2(dot(ray,east),dot(ray,north))/.092;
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
    base = mix(base,vec3(1.46),smoothstep(.51,.72,mist)*.93);
    vec3 day = base*(.06+1.42*max(sun,0.)) + vec3(.004,.02,.08);
    day += (vec3(.13,.54,1.)+max(0.,sun)*.94)*pow(r,7.)*.79;
    day += vec3(.31,.86,1.68)*smoothstep(.94,1.,r);
    return mix(day,bg,smoothstep(.985,1.01,r));
}

vec3 meteor(vec3 d, vec3 origin, float phase) {
    vec3 across = normalize(cross(origin, vec3(0.,1.,0.)));
    vec3 up = cross(across,origin);
    vec2 p = vec2(dot(d,across),dot(d,up));
    float t = mod(phase,9.5);
    vec2 a = vec2(-.62,.26)+vec2(.97,-.36)*t;
    vec2 v = p-a;
    vec2 local = vec2(dot(v,vec2(.938,-.348)),dot(v,vec2(.348,.938)));
    float tail = smoothstep(-.31,0.,local.x)*(1.-smoothstep(-.002,.004,local.x));
    float streak = tail*exp(-abs(local.y)/(.0016+.011*abs(local.x)));
    float core = 1./(1.+42000.*dot(v,v));
    return vec3(.54,.85,1.)*(streak*2.+core*3.3)*smoothstep(.0,.18,t)*
        (1.-smoothstep(1.1,1.44,t))*step(.52,dot(origin,d));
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
    sky += meteor(d,normalize(vec3(0.,.08,-1.)),elapsed)
        + meteor(d,normalize(vec3(1.,-.04,.24)),elapsed+4.1)
        + meteor(d,normalize(vec3(-.5,.12,1.)),elapsed+7.6);
    ALBEDO = earth(sky,d);
}
