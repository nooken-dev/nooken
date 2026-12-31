shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform float phase;
uniform float through;
uniform float bank;
uniform mat3 mouth;
uniform float aperture;
uniform float wind;
uniform vec3 face; // Screen UV and radius in viewport heights.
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
    float force = wind*(1.-smoothstep(.53,.95,through));
    float spin = bank*t;
    mat3 view_to_local = transpose(mat3(MODELVIEW_MATRIX));
    vec3 eye_x = view_to_local[0];
    vec3 eye_y = view_to_local[1];
    vec3 center = vec3(0., .19, 1.55);
    kind = group;
    vec3 quad = (2.*u-1.)*eye_x + edge*eye_y;
    if (group < .5) {
        // Each gust starts behind the courier, then banks into one edge
        // of the real aperture. Do not draw straight across Kitt's face.
        float stream = floor(i/3.);
        float strand = mod(i,3.);
        float family = random_at(stream+33.);
        float angle = 2.4*stream+.066*strand+u*(2.46+family*1.59)-spin*5.3;
        float wave = .5+.5*cos(14.*u-31.*spin+i);
        float width = (strand < .5 ? .082 : .011+.022*seed) * sin(PI*u)*(.54+.72*wave);
        float far_radius = (1.75+.79*family+.073*strand);
        float radius = mix(far_radius,aperture*.86,u) + edge*width;
        vec3 radial = vec3(cos(angle),sin(angle),0.);
        vec3 normal = mix(radial,mouth*vec3(-cos(angle),sin(angle),0.),smoothstep(.34,.98,u));
        vec3 pos = center + normal*radius;
        pos.z -= (4.6+1.32*family+.14*strand)*(1.-u);
        pos.y += sin(u*5.+stream+t*7.)*.26*(1.-u);
        VERTEX = pos;
        float alpha = (strand < .5 ? .135 : .11+.28*seed)*smoothstep(.0,.42,u);
        float clearance = length(vec2(pos.y+.23,pos.z+1.12));
        float readable = mix(.03,1.,smoothstep(.38,1.1,clearance))*smoothstep(-1.78,-1.19,pos.y);
        vec3 color = mix(BLUE,MINT,seed);
        ink = vec4(mix(color,PEARL,.3*wave+.21*u*u),alpha*force*readable);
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
            radius = (.66+1.1*(1.-p))*(.73+.39*orbit);
            pos = center+mouth*vec3(radius*cos(a),radius*sin(a),.86-p+.19*sin(a+orbit))*aperture;
            life = sin(PI*p)*force;
            size *= 1.04+.53*orbit;
        } else {
            p = clamp((t-.775-.046*orbit)*5.78,0.,1.);
            a = i*2.39996 + p*.58;
            radius = .16 + (.46+1.67*seed)*p*(2.-p);
            pos = vec3(cos(a)*radius,-1.78+4.*p*(1.-p)*(.22+1.12*orbit),sin(a)*radius-.27);
            life = sin(PI*p);
        }
        bool star = mod(i,17.) < .5;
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
    } else {
        // Short, curved tails at different depths race around the throat.
        float p = fract(spin*(1.2+seed)+orbit);
        float radius = .25+(1.-p)*(.85+.51*seed);
        float a = 2.4*i - spin*(5.+2.1*seed) + 2.24*log(1.4-p);
        a += bank*(1.-u)*(.28+.52*orbit);
        radius += bank*(1.-u)*.18 + edge*(.005+.013*seed)*sin(PI*u);
        VERTEX = center+mouth*vec3(radius*cos(a),radius*sin(a),.64*(1.-p)+.22*seed-.11)*aperture;
        vec3 color = seed < .17 ? HONEY : mix(BLUE,PEARL,orbit);
        ink = vec4(color,sin(PI*p)*force*(.21+.8*u));
    }
}

void fragment() {
    float coverage;
    vec3 color = ink.rgb;
    vec2 xy = vec2(UV.x*2.-1., UV.y);
    if (kind == 6. || kind == 9.) {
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
    // A foreground spark crossing a pupil reads like a broken eyelid.
    if (face.z > 0.) {
        float distance_to_face = length((SCREEN_UV-face.xy)*VIEWPORT_SIZE)/VIEWPORT_SIZE.y;
        coverage *= smoothstep(.83,1.28,distance_to_face/face.z);
    }
    ALPHA = clamp(ink.a*coverage,0.,1.);
}
