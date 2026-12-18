shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;

uniform sampler2D page : source_color, filter_linear, repeat_disable;
uniform bool live = false;
uniform float spread = 0.;
uniform vec4 gesture = vec4(0.);

float hash(float n) {
    return fract(sin(n*12.9898)*4375.5453);
}

float panel(vec2 p, vec2 half_size, float curve) {
    vec2 q = abs(p)-half_size+curve;
    return length(max(q,vec2(0.))) + min(max(q.x,q.y),0.) - curve;
}

float thread(float d, float width, float aa) {
    return 1.-smoothstep(width,width+aa,abs(d));
}

// Some web tools have no visual surface. Animate a wire globe while
// searching, without inventing a page or sampling the player's apps.
vec3 search(vec2 p, float aa) {
    float r = length(p);
    float latitude = sqrt(max(.0001,.0961-p.y*p.y));
    float meridian = min(abs(p.x-.52*latitude),abs(p.x+.52*latitude));
    float grid = min(meridian,min(abs(p.x),min(abs(p.y),abs(abs(p.y)-.147))));
    float wire = thread(grid,.004,aa)*step(r,.31)*.68+thread(r-.31,.008,aa);
    vec2 o = mat2(vec2(.95,-.312),vec2(.312,.95))*p;
    float orbit = thread(length(o*vec2(1.,3.65))-.465,.008,aa*2.);
    float angle = TIME*2.3;
    float dot_dist = length(o-vec2(.465*cos(angle),.128*sin(angle)));
    float spark = .0011/(dot_dist*dot_dist+.00054);
    vec2 ticks = vec2(abs(p.x)-.695,p.y);
    float codes = thread(ticks.y,.01,aa)*step(abs(ticks.x),.125);
    codes += thread(abs(ticks.y)-.066,.007,aa)*step(abs(ticks.x),.062+sin(TIME*3.)*.031);
    return vec3(.015,.115,.172)+vec3(.02,1.03,.94)*(wire+.5*orbit+.7*codes)
        +vec3(.9,1.26,.5)*spark+vec3(.01,.23,.35)*max(.0,1.-r*1.5);
}

// A fingertip lights a contact and sends a decaying wave across the glass.
float touch(vec2 offset, float reach, float aa) {
    float r = length(offset);
    float ticks = thread(r-.052,.0035,aa)*step(.029,max(abs(offset.x),abs(offset.y)))*step(.018,min(abs(offset.x),abs(offset.y)));
    float phase = fract(TIME*1.61);
    float echo = thread(r-.06-.14*phase,.003,aa)*(1.-phase);
    return reach*(1.4*ticks+.82*echo+.00063/(.00044+r*r));
}

void fragment() {
    vec2 uv = UV;
    if (!FRONT_FACING) uv.x = 1.-uv.x;
    vec2 p = (uv-vec2(.5,.463))*vec2(2.,1.492);
    float aa = max(fwidth(p.x),fwidth(p.y));
    // Dislocate only a few scan bands during an impulse. The source
    // remains the compositor's original texture, with no feedback pass.
    float frame = floor(TIME*19.);
    float slice = hash(frame+12.);
    float impulse = max(1.-spread,gesture.z*(1.-gesture.z)*4.);
    float tear = max(impulse,step(.92,slice)*.73);
    float row = floor(p.y*39.);
    float line = hash(row+frame*7.);
    float burst = tear*max(step(.929,line),thread(p.y-.92*(slice-.5),.017,aa));
    float shift = (.03+.049*line)*burst*sign(slice-.5);
    p.x += shift;
    vec2 bounds = vec2(.93,.552);
    float d = panel(p,bounds,.094);
    float inside = 1.-smoothstep(-aa,aa,d);
    float glow = exp(-abs(d)*39.);
    float scan = exp(-abs(p.y+.57-1.14*fract(TIME*.37))*75.);
    float bands = .5+.5*sin(p.y*335.-TIME*5.)*(1.-smoothstep(.008,.021,aa));
    float corners = smoothstep(.6,.875,abs(p.x))*smoothstep(.34,.526,abs(p.y));
    float rim = thread(d,.0045,aa) + thread(d+.024,.0026,aa)*(.18+1.2*corners);
    vec3 beam = vec3(.095,1.53,1.38);
    vec3 base = vec3(.006,.047,.113);
    float opacity = .72;
    if (live) {
        vec2 source = vec2(textureSize(page,0));
        float ratio = (source.x/max(source.y,1.)) / (bounds.x/bounds.y);
        vec2 at = .5+.5*p/bounds * max(vec2(1.),vec2(1./ratio,ratio));
        if (all(greaterThanEqual(at,vec2(.0))) && all(lessThanEqual(at,vec2(1.)))) {
            vec3 sample_rgb = texture(page,at).rgb;
            if (burst>.01) {
                sample_rgb.r = texture(page,at-vec2(.011*burst,0.)).r;
                sample_rgb.b = texture(page,at+vec2(.009*burst,0.)).b;
            }
            base = vec3(.001,.013,.031) + sample_rgb*vec3(.73,1.02,1.13);
        }
        opacity = .866;
    } else {
        base = search(p,aa);
    }
    vec2 led = vec2(abs(p.x)-.055,p.y-.626);
    float dots = thread(length(led),.011,aa) + thread(length(vec2(p.x,p.y-.626)),.011,aa);
    float flare = glow*.45 + rim + dots;
    float sweep = (1.-spread)*exp(-abs(p.x+1.-2.*spread)*9.);
    float glass = live ? .5 : 1.;
    vec2 aim = gesture.xy;
    if (FRONT_FACING) aim.x = -aim.x;
    float contact = touch(p-aim,gesture.z,aa) + touch(p-vec2(-aim.x,aim.y),gesture.w,aa);
    vec2 lattice = abs(fract(p*8.)-.5);
    float grid = thread(min(lattice.x,lattice.y),.008,aa*8.)*(1.-smoothstep(.008,.025,aa));
    float trace = smoothstep(.54,.568,p.y)*(1.-smoothstep(.564,.778,p.y));
    float fan = trace*max(.0,1.-abs(p.x)-3.9*(p.y-.55))*(.15+.11*bands);
    float energy = glass*(.043*bands+.121*scan+.018*grid)+.27*burst;
    // Write depth only for the glass so camera bokeh stays behind the page.
    if (inside+flare+fan<.007) discard;
    ALBEDO = base*(.942+.058*bands)+beam*(energy+flare+sweep+fan)
        +vec3(.52,1.42,1.71)*contact+vec3(.84,.27,.97)*burst*(.11+rim);
    ALPHA = clamp(inside*(opacity-.21*burst)+flare+fan+contact,0.,1.)*smoothstep(.0,.33,spread);
}
