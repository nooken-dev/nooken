shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_disabled;
uniform float cover;
uniform float progress;
uniform float bank;
uniform sampler2D field : filter_linear_mipmap, repeat_enable;

// Camera-space layers. The nebula barely turns, the near wisps slide
// across it and the fastest stars stretch along the rocket's heading.
float dust(vec2 p) {
    vec2 f = fract(p);
    return textureLod(field,(floor(p)+.5+f*f*(3.-2.*f))/256.,0.).r;
}

float cloud(vec2 p) {
    float n = 0.;
    float gain = .54;
    for (int i=0;i<6;i++) {
        n += dust(p)*gain;
        p = mat2(vec2(1.6,1.32),vec2(-1.32,1.6))*p + 15.;
        gain *= .49;
    }
    return n;
}

vec3 streams(vec2 p, float scale, float speed, float shutter, float pixels) {
    p.x += progress*speed;
    vec2 v = p*vec2(scale*.22,scale);
    vec3 seed = textureLod(field,(floor(v)+.5)/256.,0.).rgb;
    vec2 uv = (fract(v)-.5-(seed.xy-.5)*vec2(.29,.85))*vec2(4.54545,1.);
    float tail = shutter*(.15+.85*seed.z*seed.z)*cover;
    vec2 point = vec2(max(abs(uv.x)-tail,0.),uv.y);
    float size = scale/pixels*(.49+.68*seed.y);
    float d = dot(point,point)/(size*size);
    float shine = exp(-d*.88)+.065*exp(-d*.046);
    shine *= .07+.93*smoothstep(-1.,.78,uv.x/max(.001,tail));
    vec3 ice = mix(vec3(.26,.56,1.),vec3(1.,.81,.56),seed.x);
    return ice*shine*(.7+seed.z*seed.z*3.9)*step(.34,seed.y);
}

void fragment() {
    vec2 p = (SCREEN_UV-.5)*vec2(VIEWPORT_SIZE.x/VIEWPORT_SIZE.y,1.);
    vec2 ahead = vec2(sin(bank),-cos(bank));
    vec2 flow = vec2(dot(p,ahead),dot(p,vec2(-ahead.y,ahead.x)));
    vec2 drift = progress*vec2(.877,-.48);
    vec2 q = p+drift*.18;
    float warp = cloud(q*2.08+8.6);
    float haze = cloud(q*4.7+warp*1.5);
    float lane = abs(q.y+.32*q.x+.12+(warp-.5)*.73);
    float detail = cloud((p+drift*.49)*14.+haze*.86);
    float gas = smoothstep(.22,.87,haze*.73+detail*.27);
    float cloudlight = exp(-lane*6.5)*gas*(.44+detail*detail*1.74);
    vec3 nebula = mix(vec3(.042,.123,.44),vec3(.46,.084,.356),smoothstep(-.58,.56,q.x+.4*warp));
    vec3 sky = vec3(.002,.004,.021)+nebula*gas*gas*.29;
    sky += mix(nebula,vec3(1.18,.47,.12),smoothstep(.51,.79,haze))*cloudlight*1.6;
    // Soft, directional shutter on passing dust. Keep the ship and the
    // distant point stars at full render resolution.
    vec2 front = (p+drift*1.65)*vec2(27.,36.);
    float wisps = 0.;
    for (int i=0;i<5;i++) {
        wisps += dust(front+ahead*(float(i)-2.)*.44)*.2;
    }
    sky += vec3(.057,.32,.73)*pow(max(0.,wisps-.24),2.)*exp(-abs(lane-.31)*5.);
    float pixels = VIEWPORT_SIZE.y;
    sky += streams(flow,105.,.1,.011,pixels)*.54+streams(flow,31.,1.16,.68,pixels)+streams(flow,11.,4.4,1.52,pixels);
    ALBEDO = sky;
    ALPHA = cover;
}
