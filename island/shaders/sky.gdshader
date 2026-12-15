shader_type sky;
#include "res://weather/sky.gdshaderinc"
uniform bool interior=false;
uniform float evening : hint_range(0.,1.) = 0.0;
float star_hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yxz+33.33);
    return fract((q.x+q.y)*q.z);
}
void sky(){
    float h=smoothstep(-.075,.68,EYEDIR.y);
    vec3 day=mix(vec3(.405,.764,1.),vec3(.038,.329,.894),pow(max(.001,h),.236));
    float wash=sin(evening*3.141592);
    vec3 colour=mix(day,vec3(.926,.48,.216),wash*(1.-h)*.69);
    vec3 dusk=mix(vec3(.079,.126,.245),vec3(.016,.017,.09),sqrt(h));
    vec2 sp=SKY_COORDS*vec2(520.,260.);
    vec2 cell=floor(sp);
    float seed=star_hash(cell);
    vec2 uv=fract(sp)-.5+vec2(fract(seed*3.46)-.5,fract(seed*5.11)-.5)*.7;
    float star=1.-smoothstep(.0,.069,length(uv));
    dusk+=vec3(.85,.921,1.)*(star*step(.934,seed)*h*3.);
    vec3 outcol=mix(colour,dusk,evening*evening);
    float alignment=dot(EYEDIR,normalize(vec3(-.48,.41,-.76)));
    outcol+=vec3(1.,.877,.659)*(pow(max(0.,alignment),32.)*.22+smoothstep(.99873,.99885,alignment)*1.63);
    vec3 interior_floor=mix(vec3(.023,.044,.061),vec3(.094,.192,.187),smoothstep(-1.,-.17,EYEDIR.y));
    if(interior)outcol=mix(interior_floor,outcol,smoothstep(-.20,.038,EYEDIR.y));
    COLOR=weather_sky(outcol,EYEDIR,evening,interior);
}
