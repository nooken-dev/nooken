shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

uniform float phase = 0.;
uniform float seed_angle = 0.;
uniform vec2 extent = vec2(.5, 1.);
uniform vec3 cool_tint = vec3(.16,.91,1.);
varying float strength;
varying float gold;
varying float ribbon;

float rand1(float index) {
    return fract(sin(index * 53.137 + seed_angle) * 9243.513);
}

void vertex() {
    float id = VERTEX.x;
    float t = phase;
    float r = extent.x;
    float h = extent.y;
    float scale_by = clamp(.6 + r * .48, .64, 1.32);
    float pull = smoothstep(.19, .682, t);
    vec3 at;
    vec2 offset = vec2(0.);
    ribbon = float(id < 3.);
    if (id < 3.) {
        // Three tapering brush strokes spiral up past the surface. Their
        // trailing ends get drawn into the disappearing object last.
        float u = UV.x;
        float age = clamp(t - (1. - u)*.102, 0., 1.);
        float close = smoothstep(.26, .723, age);
        float angle = seed_angle + id * 2.094395 + age * 12.8 + u * 2.67 + close * 3.1;
        float radius = (r * 1.08 + .052 + .039 * sin(angle * 2.)) * (1. - close);
        float y = h * (-.43 + .38*u + .53*age + .14*sin(angle + t*2.3));
        at = vec3(cos(angle)*radius, y * (1. - close), sin(angle)*radius);
        float tail = sin(PI*u);
        at.y += (UV.y-.5) * (.075 + .043*id) * scale_by * tail;
        strength = tail * smoothstep(.008,.17,age) * (1. - smoothstep(.57,.726,age));
        gold = float(id == 1.);
    } else {
        // Early sparks orbit the piece. Later ones spray out from the
        // pinch point, leaving a few slow, bright embers at the end.
        float a = rand1(id);
        float b = rand1(id+34.);
        float c = rand1(id+67.);
        float burst = float(id > 25.);
        float tilt = seed_angle + 2.4*id;
        float angle = tilt + (1. - burst)*(8.7*t + 3.7*pull);
        float age = clamp((t - mix(.174*c,.56+.086*c,burst)) / mix(.71,.34+.07*b,burst),0.,1.);
        float drift = 1. - pow(1. - age, 2.);
        float radius = (r * (.75 + .43*b) + .075) * (1. - pull);
        float y = h * (.89*a-.58 + age*.48) * (1. - pull);
        if (burst > .5) {
            radius = (.23 + b*.82) * scale_by * drift;
            y = (a * 1.8 - .61) * scale_by * drift - .37*age*age;
        }
        at = vec3(cos(angle) * radius, y, sin(angle) * radius);
        strength = smoothstep(0.,.14,age) * (1. - smoothstep(.4,1.,age));
        strength *= .68 + .32 * sin(tilt + t*(31. + a*18.));
        float spin = t*2. + tilt;
        vec2 uv = UV - .5;
        offset = vec2(uv.x*cos(spin)-uv.y*sin(spin), uv.x*sin(spin)+uv.y*cos(spin));
        offset *= (.081 + .163 * b*b) * scale_by * (.6 + .4 * strength);
        gold = step(.4,c);
    }
    vec4 pos = MODELVIEW_MATRIX * vec4(at, 1.);
    pos.xy += offset;
    POSITION = PROJECTION_MATRIX * pos;
}

void fragment() {
    vec2 p = abs(UV * 2. - 1.);
    float shape;
    if (ribbon > .5) {
        shape = .29 * (1. - p.y) + .83 * exp(-p.y*p.y*48.);
    } else {
        float d = length(p);
        float star = 1. - smoothstep(.034,.092, p.x*p.y + d*.064);
        shape = star * (1. - smoothstep(.09,1.,d)) + .4*exp(-d*d*5.);
    }
    vec3 hue = mix(cool_tint, vec3(1.,.55,.09),gold);
    ALBEDO = mix(hue,vec3(1.,.97,.76),shape*.52) * (1.6 + shape);
    ALPHA = clamp(strength * shape,0.,1.);
}
