shader_type sky;
#include "res://world/weather/sky.gdshaderinc"
uniform bool interior=false;
uniform float evening : hint_range(0.,1.) = 0.0;
uniform bool cinematic=false;
uniform vec3 key_direction=vec3(-0.48,0.41,-0.76);
uniform vec4 key_color : source_color = vec4(1.0,0.94,0.81,1.0);
float star_hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yxz+33.33);
    return fract((q.x+q.y)*q.z);
}
void sky(){
    float h=smoothstep(-.075,.68,EYEDIR.y);
    vec3 day=mix(vec3(.534,.804,1.15),vec3(.028,.148,.457),pow(max(.001,h),.381));
    float wash=sin(evening*3.141592);
    vec3 rose=mix(vec3(1.37,.491,.31),vec3(.204,.106,.389),smoothstep(-.06,.43,EYEDIR.y));
    vec3 colour=mix(day,rose,wash*(1.-.37*h));
    vec3 dusk=mix(vec3(.036,.089,.218),vec3(.005,.014,.064),sqrt(h));
    vec2 sp=SKY_COORDS*vec2(520.,260.);
    vec2 cell=floor(sp);
    float seed=star_hash(cell);
    vec2 uv=fract(sp)-.5+vec2(fract(seed*3.46)-.5,fract(seed*5.11)-.5)*.7;
    float star=1.-smoothstep(.0,.069,length(uv));
    dusk+=vec3(.85,.921,1.)*(star*step(.934,seed)*h*3.);
    vec3 outcol=mix(colour,dusk,evening*evening);
    // Keep the low aureole on the sunlit side of the bay.
    vec3 sun = normalize(key_direction - vec3(0.,.23*wash,0.));
    float alignment=max(0.,dot(EYEDIR,sun));
    vec3 aureole=mix(vec3(1.,.812,.593),vec3(.413,.658,1.),evening*evening);
    outcol+=aureole*(pow(alignment,12.)*(.16+.68*wash)+pow(alignment,92.)*.43+smoothstep(.99879,.99893,alignment)*2.6);
    vec3 interior_floor=mix(vec3(.023,.044,.061),vec3(.094,.192,.187),smoothstep(-1.,-.17,EYEDIR.y));
    if(interior)outcol=mix(interior_floor,outcol,smoothstep(-.20,.038,EYEDIR.y));
    COLOR=weather_sky(outcol,EYEDIR,evening,interior);
    if (AT_CUBEMAP_PASS && cinematic) {
        // Filter these broad light sources into the existing environment map.
        // They shape highlights and shaded surfaces without drawing extra lights.
        float daylight = 1.0 - smoothstep(0.42,1.0,evening);
        float clear = 1.0 - 0.82 * clamp(precipitation.x + precipitation.y,0.0,1.0);
        float key = pow(max(0.0,dot(EYEDIR,key_direction)),18.0);
        float ground = smoothstep(0.0,0.85,-EYEDIR.y);
        COLOR += key_color.rgb * key * clear * mix(0.05,0.78,daylight);
        COLOR += mix(vec3(0.030,0.047,0.077),vec3(0.30,0.22,0.14),daylight) * ground * (interior ? 0.35 : 1.0);
    }
}
