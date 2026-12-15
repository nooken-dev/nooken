// Retain the existing sky in clear weather and inside cutaway rooms.
uniform vec2 precipitation = vec2(.0);
uniform int region_id = 0;

vec3 region_sky(vec3 clear_sky, vec3 dir, float dusk) {
    if (region_id==0) return clear_sky;
    vec3 edge=vec3(.557,.892,.912);
    vec3 high=vec3(.033,.483,.854);
    float strength=.519;
    if (region_id==2) {
        edge=vec3(.678,.848,.953);
        high=vec3(.118,.436,.821);
        strength=.451;
    } else if (region_id==3) {
        edge=vec3(.984,.758,.519);
        high=vec3(.189,.498,.816);
        strength=.562;
    } else if (region_id==4) {
        edge=vec3(.478,.633,.709);
        high=vec3(.19,.328,.548);
        strength=.727;
    }
    float h=smoothstep(-.052,.647,dir.y);
    vec3 tint=mix(edge,high,pow(max(.001,h),.457));
    float daylight=1.-smoothstep(.167,.927,dusk);
    return mix(clear_sky,tint,strength*daylight);
}

vec3 weather_sky(vec3 clear_sky, vec3 dir, float dusk, bool indoors) {
    float amount=precipitation.x+precipitation.y;
    if (indoors) return clear_sky;
    clear_sky=region_sky(clear_sky,dir,dusk);
    if (amount<.001) return clear_sky;
    float high=smoothstep(-.06,.62,dir.y);
    float snow=precipitation.y/max(amount,.001);
    vec3 edge=mix(vec3(.448,.619,.694),vec3(.696,.822,.894),snow);
    vec3 cloud=mix(vec3(.176,.282,.392),vec3(.343,.517,.663),snow);
    vec3 overcast=mix(edge,cloud,pow(max(.001,high),.51));
    overcast=mix(overcast,vec3(.633,.474,.416),sin(dusk*3.141592)*(.28-.206*high));
    overcast=mix(overcast,mix(vec3(.057,.093,.164),vec3(.013,.027,.073),high),dusk*dusk);
    return mix(clear_sky,overcast,.856*amount);
}
