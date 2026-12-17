shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform float phase;
uniform float through;
uniform float bank;
varying vec4 ink;

float random_at(float index) {
    return fract(sin(index * 59.49 + 4.02) * 1373.31);
}

// One mesh carries the flowing ribbons, individual bright flecks and the
// impact ripples. Its local +Z axis always points in the direction of travel.
void vertex() {
    float group = VERTEX.x;
    float i = VERTEX.y;
    float seed = random_at(i);
    float u = UV.x;
    float edge = UV.y;
    float t = phase;
    float force = smoothstep(.008,.182,t) * (1. - smoothstep(.67,.835,t));
    float speed = smoothstep(.13,.36,t)*(1.-smoothstep(.52,.76,t));
    mat3 view_to_local = transpose(mat3(MODELVIEW_MATRIX));
    vec3 eye_x = view_to_local[0];
    vec3 eye_y = view_to_local[1];
    vec3 center = vec3(0.,.19,1.55);
    // Keep the departing vortex behind the courier as the camera pulls back.
    if (bank < 0.) {
        center -= view_to_local[2] * (.75 * (1.-through));
    }
    vec3 mint = vec3(.012,1.54,1.16);
    vec3 sky = vec3(.025,.59,1.81);
    vec3 white = vec3(1.64,2.04,2.13);
    if (group < 1.5) {
        bool inner = group > .5;
        float ratio = 1.-u;
        float spiral = inner ? 5.25+seed*.55 : 2.15+seed*1.45;
        float angle = 2.4*i + bank*(t*(inner ? 14. : 7.)+u*spiral);
        float radius = (inner ? .90 : 2.14+.74*seed) * pow(ratio,.77);
        float profile = sin(3.14159*u);
        float width = (inner ? .018+.027*seed : .009+.022*seed) * profile;
        width *= 1.+.22*sin(23.*u-t*17.+i);
        vec3 radial = vec3(sin(angle),cos(angle),0.);
        vec3 fan = eye_x*sin(angle)+eye_y*cos(angle);
        vec3 normal = mix(radial,fan,inner ? .84 : .5*u*u);
        vec3 pos = center + normal*(radius + edge*width);
        pos.z -= (inner ? .21 : 5.+1.5*seed)*ratio;
        pos.y += (inner ? .0 : sin(u*5.+i+t*7.)*.23*ratio);
        VERTEX = pos;
        vec3 color = mix(sky,mint,seed);
        float streak = smoothstep(.19,.97,cos(13.*u-32.*bank*t+i));
        color = mix(color,white,.23*streak+.25*u*u);
        float alpha = inner ? .77 : (.14+.40*seed)*smoothstep(.0,.38,u);
        // Break up foreground strands in the face and outstretched hand area.
        float clearance = length(vec2(pos.y+.23,pos.z+1.12));
        float readable = inner ? 1. : mix(.12,1.,smoothstep(.28,.94,clearance));
        ink = vec4(color,alpha*force*readable);
    } else if (group < 2.5) {
        // Little dashes trace individual air currents into the eye.
        float p = fract(bank*t*(1.5+1.4*seed)+random_at(i+97.));
        float a = i*2.39996 + bank*(2.38*p + t*5.);
        float radius = (.34+2.55*random_at(i+317.))*(1.-p*p);
        vec3 pos = center + vec3(sin(a)*radius,cos(a)*radius,-5.65*(1.-p));
        float size = (.004+.011*seed)*sin(3.14159*p);
        VERTEX = pos+eye_y*edge*size + (u-.5)*size*(eye_x*2.+vec3(0.,0.,speed*6.));
        ink = vec4(mix(mint,white,seed),force*(.38+.60*seed));
    } else if (group < 3.5) {
        // Two broken crescents curl out along the ground on touchdown.
        float p = clamp((t-.781-i*.017)*5.25,0.,1.);
        float a = u*4.38+i*3.14+p*1.45;
        float radius = .23+1.88*(1.-pow(1.-p,3.));
        radius += edge*.07*sin(3.14159*u)*(1.-p);
        VERTEX = vec3(sin(a)*radius,-1.765+.10*p,cos(a)*radius-.27);
        ink = vec4(mix(white,mint,p),sin(3.14159*p)*.72);
    } else if (group < 4.5) {
        // A very soft pearl of light where the streamlines meet.
        float size = (.21+.047*sin(t*34.)) * (i+.7);
        VERTEX = center + size*((2.*u-1.)*eye_x+edge*eye_y);
        ink = vec4(mix(white,mint,i*.4),force*(1.-i*.39));
    } else {
        float size = (.02+1.34*force)*(1.+through*.9);
        VERTEX = center + size*((2.*u-1.)*eye_x + edge*eye_y);
        ink = vec4(mint,force);
    }
}

// The centre is opaque, with a soft fringe. Several speeds of winding
// filaments make the eye look deep as the lens dives into it.
vec4 portal(vec2 xy) {
    float r = max(length(xy),.0001);
    float a = atan(xy.y,xy.x) + bank*phase*11. - log(r+.09)*2.46;
    float curl = a + .075*sin(a*3.+r*9.) + .035*sin(9.*a-16.*r);
    float braid = .5+.5*sin(curl*6.+2.1*sin(r*8.+phase*14.));
    float fine = .5+.5*cos(curl*18.-r*9.+phase*31.);
    float spray = pow(fine,11.)*(.5+.5*sin(11.*a+r*31.));
    float energy = .44*braid + .83*pow(braid,9.) + 1.18*spray;
    float fade = 1.-smoothstep(.32,.93,r+.12*braid);
    float pupil = 1.-smoothstep(.0,.21,r);
    float rim = exp(-abs(r-.39+.04*sin(curl*4.))*17.);
    vec3 tint = mix(vec3(.002,.047,.14),vec3(.0,.28,.35),fade);
    tint += vec3(.025,1.19,1.22) * (energy+.36*rim);
    tint += vec3(1.,1.45,1.56) * (3.2*pupil+.78*pow(braid,24.)+spray);
    float alpha = fade*(.79+.56*energy) + .35*rim;
    return vec4(tint, min(1.,alpha)*(1.-smoothstep(.78,1.,r)));
}

void fragment() {
    float coverage = 1. - smoothstep(.14,1.,abs(UV.y));
    vec3 color = ink.rgb;
    if (UV2.x>1.5) {
        vec4 eye = portal(vec2(UV.x*2.-1.,UV.y));
        coverage = eye.a;
        color = eye.rgb;
    } else if (UV2.x>.5) {
        float d = length(vec2(UV.x*2.-1.,UV.y));
        coverage = pow(max(0.,1.-d),2.);
    } else {
        coverage *= smoothstep(.0,.12,min(UV.x,1.-UV.x));
    }
    ALBEDO = color;
    ALPHA = clamp(ink.a*coverage,0.,1.);
}
