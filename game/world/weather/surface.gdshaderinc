// x = rain, y = fine snow. Cover is a world-anchored plan of the island.
// A dry patch under a roof remains dry when that roof is cut away by the camera.
uniform vec2 precipitation = vec2(.0);
uniform sampler2D weather_cover : hint_default_black, repeat_disable, filter_linear;

float wx_seed(vec2 p) {
    vec3 q=fract(p.xyx*vec3(.107,.113,.119));
    q+=dot(q,q.yzx+19.31);
    return fract((q.x+q.y)*q.z);
}

float wx_cloud(vec2 p) {
    ivec2 key = ivec2(floor(p));
    vec2 t=fract(p);
    t=t*t*(3.-2.*t);
    return mix(mix(wx_seed(vec2(key)), wx_seed(vec2(key + ivec2(1,0))), t.x),
        mix(wx_seed(vec2(key + ivec2(0,1))), wx_seed(vec2(key + ivec2(1,1))), t.x), t.y);
}

vec3 weather_surface(vec3 base, vec2 p, float grass) {
    if (precipitation.x+precipitation.y<.001) {
        return base;
    }
    float cover=textureLod(weather_cover,p/48.+.5,0.).g;
    float exposed=1.-smoothstep(.0,.92,cover);
    float broad=wx_cloud(p*.92);
    float speckle=wx_cloud(p*5.13);
    float pool=.84*broad+.16*speckle;
    vec3 color=base;
    if (precipitation.x>.0) {
        // Shallow irregular pools between the stones. The meadow absorbs
        // more water, leaving only a hint of the reflected overcast sky.
        float sheen=smoothstep(.617,.692,pool);
        float lip=smoothstep(.607,.633,pool)*(1.-smoothstep(.642,.67,pool));
        vec3 damp=base*mix(vec3(.64,.71,.77),vec3(.68,.812,.912),grass);
        vec3 reflection=vec3(.212,.374,.479)*(.69+.41*speckle);
        damp=mix(damp,reflection,sheen*mix(.368,.156,grass));
        damp+=vec3(.083,.111,.121)*lip*mix(.63,.316,grass);
        color=mix(color,damp,precipitation.x*exposed);
    }
    if (precipitation.y>.0) {
        float slope=.641-.249*grass;
        float patch=smoothstep(slope-.161,slope+.113,pool);
        float depth=mix(.121,.758,grass)*(.26+.92*patch);
        vec3 frost=mix(vec3(.577,.793,.908),vec3(.906,.959,1.),speckle);
        color=mix(color,frost,precipitation.y*exposed*depth);
    }
    return color;
}
