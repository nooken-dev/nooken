shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform float phase = 0.;
uniform float clock = 0.;
uniform vec3 anchor = vec3(.5,.67,.38);

void vertex() {
    POSITION = vec4(VERTEX.xy * 2., 1., 1.);
}

float sparkles(vec2 p, float speed) {
    p.y -= clock*speed;
    vec2 cell = floor(p);
    vec2 seed = fract(sin(vec2(dot(cell,vec2(37.,17.)),dot(cell,vec2(5.,83.))))*4879.3);
    vec2 v = fract(p)-.2-.6*seed;
    float flare = max(0.,1.-abs(v.x*v.y)*142.)*max(0.,1.-length(v)*3.);
    return (flare + exp(-dot(v,v)*176.))*smoothstep(.76,.99,seed.x);
}

void fragment() {
    float aspect = VIEWPORT_SIZE.x/VIEWPORT_SIZE.y;
    vec2 p = (SCREEN_UV-anchor.xy)*vec2(aspect,-1.)/anchor.z;
    float lift = smoothstep(.04,.6,phase);
    float height = smoothstep(-.09,.04,p.y)*(1.-smoothstep(lift*.62,.42+lift*1.48,p.y));
    float beam = height*(1.-smoothstep(.31,.355,abs(p.x)));
    float streams = pow(.5+.5*cos(p.x*147.+sin(p.x*62.)+clock*4.),6.);
    float edge = exp(-abs(abs(p.x)-.325)*93.)*height;
    float ring = 0.;
    for (int i=0; i<3; ++i) {
        float h = fract(phase*1.35+float(i)/3.);
        float radius = .342*(1.-.35*smoothstep(.68,1.,h));
        float band = abs(length(vec2(p.x,(p.y-h*1.21)*4.8))-radius);
        ring += exp(-band*64.)*sin(h*PI);
    }
    vec3 ice = vec3(.17,.84,1.2);
    vec3 gold = vec3(1.8,.93,.22);
    vec3 color = ice*(.35+.4*streams)+edge*ice*1.75+ring*vec3(1.2,2.3,2.9);
    float flecks = sparkles(p*vec2(9.,6.),5.)*height;
    color += gold*flecks*4.;
    float opacity = lift*min(1.,beam*(.24+.34*streams)+edge+ring+flecks);
    // The centre of the transfer is completely opaque for several frames.
    // Both halves use the same coordinates even when the camera changes.
    vec2 uv = (SCREEN_UV-.5)*vec2(aspect,1.);
    float stretch = smoothstep(.48,.94,phase);
    float wipe = 1.-smoothstep(-.09,.08,abs(uv.x)-stretch*(aspect*.5+.22)+.09);
    float filament = pow(.5+.5*sin(uv.x*87.+2.*sin(uv.x*31.)+clock*3.),9.);
    vec3 veil = mix(vec3(.026,.053,.19),vec3(.08,.63,.95),exp(-abs(uv.x)*3.));
    veil *= .68+.3*filament+.22*sin(uv.y*4.+uv.x*11.-clock*14.);
    veil += ice*exp(-abs(uv.x)*30.)*1.2;
    veil += vec3(.8,1.,1.)*sparkles(uv*vec2(24.,14.),7.)*2.;
    veil += gold*exp(-abs(uv.x)*108.)*.93;
    ALBEDO = mix(color,veil,wipe);
    ALPHA = mix(opacity,1.,wipe);
}
