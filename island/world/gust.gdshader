shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform float phase;
uniform float through;
uniform float bank;
varying vec4 ink;
varying flat float kind;

float random_at(float index) {
    return fract(sin(index * 59.49 + 4.02) * 1373.31);
}

const vec3 MINT = vec3(.015, 1.45, 1.05);
const vec3 BLUE = vec3(.025, .48, 1.82);
const vec3 PEARL = vec3(1.64, 2.04, 2.13);
const vec3 HONEY = vec3(2.6, 1.27, .21);

// A single immutable mesh carries all the particles and ribbons. The flight
// clock drives both sides of the portal, including a seek or an early skip.
void vertex() {
    float group = VERTEX.x;
    float i = VERTEX.y;
    float seed = random_at(i + 1.);
    float orbit = random_at(i + 317.);
    float u = UV.x;
    float edge = UV.y;
    float t = phase;
    float force = smoothstep(.008, .182, t) * (1. - smoothstep(.67, .835, t));
    float spin = bank*t;
    mat3 view_to_local = transpose(mat3(MODELVIEW_MATRIX));
    vec3 eye_x = view_to_local[0];
    vec3 eye_y = view_to_local[1];
    vec3 facing = view_to_local[2];
    vec3 center = vec3(0., .19, 1.55);
    if (bank < 0.) {
        center -= facing * (.75 * (1.-through));
    }
    kind = group;
    vec3 quad = (2.*u-1.)*eye_x + edge*eye_y;
    if (group < 1.5) {
        bool inner = group > .5;
        float ratio = 1.-u;
        // A broad wisp and two finer strands bend together in each gust.
        float stream = floor(i/3.);
        float strand = mod(i,3.);
        float family = random_at(stream+33.);
        float spiral = inner ? 4.7+seed*1.87 : 2.6+family*1.98;
        float angle = (inner ? 2.4*i : 2.4*stream+.077*strand) + u*spiral - spin*(inner ? 9. : 6.);
        float radius = (inner ? .98+.32*orbit : 1.96+.74*family+.073*strand)*pow(ratio,.72);
        float profile = sin(PI*u);
        float wave = .5+.5*cos(14.*u-42.*spin+i);
        float width = (inner ? .021+.039*seed : (strand < .5 ? .135 : .021+.027*seed)) * profile * (.54+.72*wave);
        vec3 radial = vec3(cos(angle),sin(angle),0.);
        vec3 fan = eye_x*cos(angle)+eye_y*sin(angle);
        vec3 normal = mix(radial, fan, inner ? .93 : .28+.56*u*u);
        vec3 pos = center + normal*(radius+edge*width);
        pos.z -= (inner ? .17 : 4.6+1.32*family+.14*strand)*ratio;
        pos.y += inner ? 0. : sin(u*5.+stream+t*7.)*.29*ratio;
        VERTEX = pos;
        float alpha = inner ? .56 : (strand < .5 ? .21 : .23+.44*seed)*smoothstep(.0,.42,u);
        float clearance = length(vec2(pos.y+.23,pos.z+1.12));
        float readable = inner ? 1. : mix(.04,1.,smoothstep(.38,1.1,clearance));
        readable *= smoothstep(-1.78,-1.19,pos.y);
        vec3 color = mix(BLUE,MINT,seed);
        ink = vec4(mix(color,PEARL,.32*wave+.25*u*u),alpha*force*readable);
    } else if (group == 2. || group == 6. || group == 8.) {
        // Billboards follow a funnel, wind around the lip, or scatter from
        // the shoes. Different speeds and lifetimes break up regular rings.
        vec3 pos;
        float life;
        float radius;
        float a;
        float size = .019+.048*seed*seed;
        float blink = .5+.5*sin(phase*(26.+17.*seed)+i*5.);
        float p = fract(spin*(1.22+1.47*seed)+random_at(i+97.));
        if (group == 2.) {
            a = i*2.39996 + 4.84*p - spin*2.2;
            radius = (.68+1.96*orbit)*sqrt(1.-p);
            vec3 sweep = mix(vec3(1.,0.,0.),eye_x,.54*p);
            pos = center + radius*(cos(a)*sweep+sin(a)*eye_y);
            pos.z -= 5.08*(1.-p);
            life = smoothstep(0.,.16,p)*(1.-smoothstep(.87,1.,p))*force;
            life *= mix(.09,1.,smoothstep(.21,.76,length(vec2(pos.y+.23,pos.z+1.12))));
        } else if (group == 6.) {
            a = i*2.39996 - spin*(4.+4.*orbit) + 2.18*log(1.4-p);
            radius = (.28+1.37*(1.-p))*(.71+.42*orbit);
            pos = center + radius*(cos(a)*eye_x+sin(a)*eye_y);
            pos += facing*(.38*orbit-.17+.28*sin(a+orbit));
            life = sin(PI*p)*force;
            size *= 1.04+.53*orbit;
        } else {
            p = clamp((t-.775-.046*orbit)*5.78,0.,1.);
            a = i*2.39996 + p*.58;
            radius = .16 + (.46+1.67*seed)*p*(2.-p);
            pos = vec3(cos(a)*radius,-1.78+4.*p*(1.-p)*(.22+1.12*orbit),sin(a)*radius-.27);
            life = sin(PI*p);
        }
        bool star = mod(i,7.) < .5;
        size *= (.7+.45*blink)*(star ? 1.96 : 1.);
        VERTEX = pos + quad*size*smoothstep(.0,.14,life);
        vec3 light = orbit < .23 ? HONEY : mix(MINT,PEARL,.18+.81*seed);
        ink = vec4(light,life*(.61+.55*blink));
        kind = star ? 9. : 6.;
    } else if (group == 3.) {
        float p = clamp((t-.781-i*.017)*5.25,0.,1.);
        float a = u*4.12+i*2.1+p*1.45;
        float radius = .23+(1.77+.18*i)*(1.-pow(1.-p,3.));
        radius += edge*.095*sin(PI*u)*(1.-p);
        VERTEX = vec3(sin(a)*radius,-1.775+.12*p,cos(a)*radius-.27);
        ink = vec4(mix(PEARL,MINT,p),sin(PI*p)*.77);
    } else if (group == 4.) {
        float size = (.22+.035*sin(t*31.)) * (i+.60);
        VERTEX = center + size*quad;
        ink = vec4(mix(PEARL,MINT,i*.4),force*(.92-i*.38));
    } else if (group == 5.) {
        float size = (.01+1.48*force)*(1.+through*.66);
        VERTEX = center + size*quad;
        ink = vec4(MINT,force);
    } else {
        // Short, curved tails at different depths race around the throat.
        float p = fract(spin*(1.2+seed)+orbit);
        float radius = .25+(1.-p)*(.85+.51*seed);
        float a = 2.4*i - spin*(5.+2.1*seed) + 2.24*log(1.4-p);
        a += bank*(1.-u)*(.28+.52*orbit);
        radius += bank*(1.-u)*.18 + edge*(.005+.013*seed)*sin(PI*u);
        VERTEX = center+radius*(eye_x*cos(a)+eye_y*sin(a))+facing*(.29*seed-.09);
        vec3 color = seed < .17 ? HONEY : mix(BLUE,PEARL,orbit);
        ink = vec4(color,sin(PI*p)*force*(.21+.8*u));
    }
}

// Counter-rotating ripples modulate a logarithmic spiral. Keep a blue
// hollow between the white eye and the crest so the tunnel reads at noon.
vec4 portal(vec2 xy) {
    float r = max(length(xy),.0001);
    float t = bank*phase;
    float theta = atan(xy.y,xy.x);
    float a = theta + t*7.2 - log(r+.064)*2.62;
    float eddy = sin(3.*a+r*15.-t*12.)+.52*sin(7.*a-r*21.+t*15.);
    float curl = a + .117*eddy + .028*sin(12.*a+22.*r-t*8.);
    float crest = .5+.5*cos(curl*5.+1.43*sin(9.*r+t*10.));
    float lace = .5+.5*sin(curl*16.-r*15.+t*32.);
    float spray = .5+.5*cos(31.*a+r*48.+3.*eddy-t*29.);
    float density = .26*crest+.65*pow(crest,5.)+.32*pow(lace,6.)+.16*pow(spray,9.);
    float contour = r+.06*eddy+.025*sin(6.*a-11.*r+t*14.);
    float falloff = 1.-smoothstep(.36,.91,contour-.13*crest);
    float pupil = 1.-smoothstep(.016,.165,r);
    float rim = exp(-abs(contour-.59)*10.);
    float froth = pow(crest,19.)*(.35+.65*lace)+.67*pow(lace,14.)*crest;
    vec3 tint = mix(vec3(.011,.034,.21),vec3(.008,.29,.43),crest);
    tint += mix(vec3(.012,.4,1.24),vec3(.04,1.08,.95),smoothstep(.18,.64,r))*(density+.35*rim);
    tint += vec3(.96,1.34,1.45)*(3.1*pupil+1.08*froth+.17*rim);
    float alpha = falloff*(.88+.46*density)+.27*rim;
    return vec4(tint,min(1.,alpha)*(1.-smoothstep(.76,1.,r)));
}

void fragment() {
    float coverage;
    vec3 color = ink.rgb;
    vec2 xy = vec2(UV.x*2.-1., UV.y);
    if (kind == 5.) {
        vec4 eye = portal(xy);
        coverage = eye.a;
        color = eye.rgb;
    } else if (kind == 4.) {
        coverage = pow(max(0.,1.-length(xy)),2.);
    } else if (kind == 6. || kind == 9.) {
        float d = length(xy);
        float core = 1.-smoothstep(.055,.325,d);
        float glow = max(0.,1.-d);
        float rays = 0.;
        if (kind == 9.) {
            vec2 p = abs(xy);
            rays = (1.-smoothstep(.02,.11,min(p.x,p.y)))*glow;
        }
        color += vec3(.65,.63,.51)*(core+.57*rays);
        coverage = core+.49*glow*glow+1.76*rays;
    } else {
        float profile = abs(UV.y);
        coverage = (.62*(1.-smoothstep(.0,.29,profile))+.38*(1.-smoothstep(.0,1.,profile)));
        coverage *= smoothstep(.0,.1,min(UV.x,1.-UV.x));
    }
    ALBEDO = color;
    ALPHA = clamp(ink.a*coverage,0.,1.);
}
