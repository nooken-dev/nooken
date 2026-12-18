shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;

uniform sampler2D page : source_color, filter_linear, repeat_disable;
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
    // Keep live video steady. The rim carries most of the interference.
    burst *= mix(.14,1.,smoothstep(.69,.91,abs(p.x)));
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
    vec2 led = vec2(abs(p.x)-.055,p.y-.626);
    float dots = thread(length(led),.011,aa) + thread(length(vec2(p.x,p.y-.626)),.011,aa);
    float flare = glow*.45 + rim + dots;
    float sweep = (1.-spread)*exp(-abs(p.x+1.-2.*spread)*9.);
    // A slight change in the rim follows the hands without covering the page.
    flare *= 1.+.19*gesture.z+.13*gesture.w;
    vec2 lattice = abs(fract(p*8.)-.5);
    float grid = thread(min(lattice.x,lattice.y),.008,aa*8.)*(1.-smoothstep(.008,.025,aa));
    float trace = smoothstep(.54,.568,p.y)*(1.-smoothstep(.564,.778,p.y));
    float fan = trace*max(.0,1.-abs(p.x)-3.9*(p.y-.55))*(.15+.11*bands);
    float energy = .245*(.043*bands+.121*scan+.018*grid)+.27*burst;
    // Write depth only for the glass so camera bokeh stays behind the page.
    if (inside+flare+fan<.007) discard;
    ALBEDO = base*(.942+.058*bands)+beam*(energy+flare+sweep+fan)
        +vec3(.84,.27,.97)*burst*(.11+rim);
    ALPHA = clamp(inside*(.949-.21*burst)+flare+fan,0.,1.)*smoothstep(.0,.33,spread);
}
