shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform float dusk = 0.;
varying flat int kind;
varying float legs;
varying float spread;

vec2 turn(vec2 p, float a) {
    return mat2(vec2(cos(a),-sin(a)),vec2(sin(a),cos(a)))*p;
}

vec2 perch(float n, float variant) {
    return fract(sin(vec2(n*13.37+variant,n*19.7+variant+3.))*4375.2)*2.-1.;
}

void vertex() {
    kind = int(round(INSTANCE_CUSTOM.r*2.));
    float seed = INSTANCE_CUSTOM.g;
    float phase = INSTANCE_CUSTOM.b;
    legs = 0.;
    spread = 0.;
    vec2 p = VERTEX.xz;
    if (kind == 0) {
        // A loose drift interrupted by short darts. The wings are lighter
        // than the body so they read against flowers as the fly turns.
        float t = TIME*(1.48+.41*seed)+phase*13.1;
        float dart = sin(t*3.61+phase)*smoothstep(.15,.94,sin(t*.69));
        vec2 offset = vec2(.36*sin(t)+.25*dart,.30*cos(t*.83)+.11*dart);
        p = turn(p*(.13+.04*seed),atan(.36*cos(t),-.25*sin(t*.83)))+offset;
        VERTEX.y += .12*sin(t*1.57)+.063*dart;
        spread = .74+.26*sin(TIME*(97.+seed*17.)+phase*17.);
    } else if (kind == 1) {
        // Each hop ends at the next resting spot, which becomes the start
        // of the following hop. Most of the interval is spent on the ground.
        float t = TIME*(.168+.073*seed)+phase*6.1;
        float cycle = floor(t);
        float beat = fract(t);
        vec2 from = perch(cycle,seed);
        vec2 to = perch(cycle+1.,seed);
        vec2 direction = to-from;
        float hop = smoothstep(.045,.137,beat);
        float lift = sin(hop*3.14159);
        float yaw = atan(direction.x,direction.y);
        vec2 last = from-perch(cycle-1.,seed);
        float angle = atan(last.x,last.y)-yaw;
        yaw += atan(sin(angle),cos(angle))*(1.-smoothstep(.014,.064,beat));
        p = turn(p*(.21+.02*seed),yaw)+mix(from,to,hop)*.23;
        VERTEX.y += .23*lift;
        legs = lift;
    } else {
        float path = fract(TIME*(.145+.019*seed)+phase);
        float side = mix(1.,-1.,INSTANCE_CUSTOM.a);
        float t = TIME*21.+phase*37.;
        float cover = smoothstep(.009,.068,min(path,1.-path));
        p = p*side*.12*cover;
        p += vec2(side*.043+.051*sin(path*10.5*side)+.013*sin(t*.61),(path-.5)*1.38*side);
        legs = sin(t);
    }
    VERTEX.xz = p;
}

float oval(vec2 p, vec2 center, vec2 radii) {
    return length((p-center)/radii);
}

float limb(vec2 p, vec2 a, vec2 b, float width) {
    vec2 d = b-a;
    return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.))/width;
}

void fragment() {
    vec2 p = UV*2.-1.;
    p.x = abs(p.x);
    float shape = 10.;
    vec3 color = vec3(.105,.075,.048);
    if (kind == 0) {
        float body = min(oval(p,vec2(0.,-.13),vec2(.22,.43)),
            oval(p,vec2(0.,.29),vec2(.25,.23)));
        float wing = oval(vec2(p.x,p.y+p.x*.47),vec2(.42*spread,.03),vec2(.34*spread,.28));
        shape = min(body,wing);
        color = body<1. ? mix(vec3(.11,.19,.17),vec3(.30,.43,.37),clamp(p.y+.33,0.,1.)) : vec3(.65,.73,.63);
    } else if (kind == 1) {
        float body = min(oval(p,vec2(0.,-.18),vec2(.24,.63)),
            oval(p,vec2(0.,.39),vec2(.24,.26)));
        float hind = limb(p,vec2(.15,-.34),vec2(.57,.04-.22*legs),.079);
        float foot = limb(p,vec2(.57,.04-.22*legs),vec2(.73,-.55-.16*legs),.045);
        float feeler = limb(p,vec2(.11,.54),vec2(.27,.96),.028);
        shape = min(min(body,feeler),min(hind,foot));
        color = mix(vec3(.16,.20,.072),vec3(.50,.48,.22),clamp(.62-p.x-p.y*.21,0.,1.));
    } else {
        float body = min(oval(p,vec2(0.,-.45),vec2(.24,.33)),
            min(oval(p,vec2(0.,-.02),vec2(.15,.26)),oval(p,vec2(0.,.27),vec2(.20,.19))));
        float feet = limb(p,vec2(.06,-.12),vec2(.49,-.55+.12*legs),.055);
        feet = min(feet,limb(p,vec2(.09,.02),vec2(.54,-.05-.12*legs),.050));
        feet = min(feet,limb(p,vec2(.08,.14),vec2(.46,.38+.12*legs),.047));
        shape = min(body,feet);
        color += vec3(.10,.067,.043)*clamp(.7-p.x-p.y,0.,1.);
    }
    if (shape>1.) {
        discard;
    }
    ALBEDO = color*(1.-.75*dusk);
}
