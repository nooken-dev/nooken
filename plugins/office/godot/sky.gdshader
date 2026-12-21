shader_type sky;
#include "res://plugins/external/office/atmosphere.gdshaderinc"

// TIME would invalidate the reflection map every frame, even when the
// cubemap pass bypasses the cloud branch. Advance only in visible sky.
uniform float cloud_offset = 0.;
float value_noise(vec2 p) {
    vec2 f=fract(p);
    vec2 i=floor(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash_cell(i),hash_cell(i+vec2(1,0)),f.x),
        mix(hash_cell(i+vec2(0,1)),hash_cell(i+vec2(1)),f.x), f.y);
}

float bank(vec2 p) {
    float n=.61*value_noise(p);
    p=mat2(vec2(1.88,1.06),vec2(-1.06,1.88))*p;
    n+=.265*value_noise(p+17.);
    return n+.125*value_noise(p*2.13);
}

void sky() {
    vec3 ray=EYEDIR;
    float dusk=sin(PI*evening);
    float night=smoothstep(.52,1.,evening);
    float h=smoothstep(-.049,.55,ray.y);
    float facing=max(0.,dot(ray,sun_dir));
    vec3 air=horizon(ray);
    vec3 zenith=mix(vec3(.042,.341,.89),vec3(.211,.216,.58),dusk);
    zenith=mix(zenith,vec3(.008,.015,.086),night);
    if (weather!=0) zenith=mix(zenith,mist,weather==2 ? .57 : .26);
    vec3 sky=mix(air,zenith,pow(max(.001,h),.4));
    if (weather==0) {
        sky+=sunlight*(pow(facing,36.)*.47 + pow(facing,362.)*.61)*(1.-.74*night);
        float orb=smoothstep(.99934,.99947,facing);
        sky=mix(sky,mix(vec3(4.,3.51,2.08),vec3(1.42,1.63,1.88),night),orb);
    }
    if (!AT_CUBEMAP_PASS) {
        vec2 stars=SKY_COORDS*vec2(490.,245.);
        float spark=1.-smoothstep(.015,.101,length(fract(stars)-.5));
        sky+=vec3(1.6,1.77,2.)*step(.934,hash_cell(floor(stars)))*spark*night*smoothstep(.02,.24,ray.y);
        if (ray.y>0.) {
            vec2 uv=ray.xz*1.68/(ray.y+.14)+vec2(cloud_offset,0.);
            float clouds=bank(uv);
            float mask=smoothstep(.475,.679,clouds+(weather!=0 ? .187 : 0.))*smoothstep(.012,.165,ray.y);
            vec3 cloud=mix(vec3(.76,.852,.95),vec3(1.23,1.15,1.),smoothstep(.51,.806,clouds));
            cloud=mix(cloud,vec3(1.25,.493,.335),dusk*.72);
            if (weather!=0) cloud=mix(cloud,mist*.76,.81);
            cloud=mix(cloud,vec3(.046,.084,.176),night);
            sky=mix(sky,cloud,mask*.91);
        }
        // Two ridgelines on the far side of the water, continuous at north.
        vec2 azimuth=normalize(ray.xz+vec2(.000001));
        float distant=bank(azimuth*7.2)*.218-.039;
        float ridge=bank(azimuth*11.7)*.124-.052;
        float weight=weather==0 ? 1. : .31;
        if (ray.y<distant) sky=mix(sky,air*vec3(.349,.541,.827),weight*.91);
        if (ray.y<ridge) sky=mix(sky,air*vec3(.109,.404,.513),weight);
    }
    vec3 sea=mix(vec3(.053,.294,.447),vec3(.026,.07,.164),night);
    COLOR=mix(mix(sea,air,.21),sky,smoothstep(-.084,-.021,ray.y));
}
