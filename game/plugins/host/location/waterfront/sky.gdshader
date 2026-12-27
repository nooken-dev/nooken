shader_type sky;
#include "res://plugins/host/location/waterfront/atmosphere.gdshaderinc"
#include "res://plugins/host/location/waterfront/glazing.gdshaderinc"

#include "res://assets/shaders/brushwork.gdshaderinc"

// TIME would invalidate the reflection map every frame, even when the
// cubemap pass bypasses the cloud branch. Advance only in visible sky.
uniform float cloud_offset = 0.;

float bank(vec2 p) {
    vec4 wash=textureLod(strokes,p*.21,0.);
    return dot(wash.rag,vec3(.62,.29,.09));
}

vec3 waterfront_sky(vec3 ray, vec2 coords, bool cubemap) {
    float dusk=sin(PI*evening);
    float night=smoothstep(.52,1.,evening);
    float h=smoothstep(-.049,.55,ray.y);
    float facing=max(0.,dot(ray,sun_dir));
    vec3 air=horizon(ray);
    vec3 zenith=mix(vec3(.028,.148,.457),vec3(.204,.106,.389),dusk);
    zenith=mix(zenith,vec3(.008,.015,.086),night);
    if (weather!=0) zenith=mix(zenith,mist,weather==2 ? .57 : .26);
    vec3 sky=mix(air,zenith,pow(max(.001,h),.4));
    if (weather==0) {
        sky+=sunlight*(pow(facing,36.)*.47 + pow(facing,362.)*.61)*(1.-.74*night);
        float orb=smoothstep(.99934,.99947,facing);
        sky=mix(sky,mix(vec3(4.,3.51,2.08),vec3(1.42,1.63,1.88),night),orb);
    }
    if (!cubemap) {
        vec2 stars=coords*vec2(490.,245.);
        float spark=1.-smoothstep(.015,.101,length(fract(stars)-.5));
        sky+=vec3(1.6,1.77,2.)*step(.934,hash_cell(floor(stars)))*spark*night*smoothstep(.02,.24,ray.y);
        if (ray.y>0.) {
            vec2 uv=ray.xz*1.68/(ray.y+.14)+vec2(cloud_offset,0.);
            vec4 marks=textureLod(strokes,uv*vec2(.184,.23),0.);
            float clouds=dot(marks.rag,vec3(.58,.32,.1));
            float mask=smoothstep(.475,.679,clouds+(weather!=0 ? .187 : 0.))*smoothstep(.012,.165,ray.y);
            vec3 cloud=mix(vec3(.496,.676,.947),vec3(1.37,1.19,.938),smoothstep(.51,.806,clouds));
            cloud=mix(cloud,vec3(1.43,.511,.331),dusk*.78);
            if (weather!=0) cloud=mix(cloud,mist*.76,.81);
            cloud=mix(cloud,vec3(.046,.084,.176),night);
            sky=mix(sky,cloud,mask*.91);
        }
        // Two ridgelines on the far side of the water, continuous at north.
        vec2 azimuth=normalize(ray.xz+vec2(.000001));
        float distant=bank(azimuth*6.3)*.218-.039;
        float ridge=bank(azimuth*11.7)*.124-.052;
        float weight=weather==0 ? 1. : .31;
        if (ray.y<distant) sky=mix(sky,air*vec3(.264,.438,.733),weight*.91);
        if (ray.y<ridge) sky=mix(sky,air*vec3(.063,.307,.443),weight);
    }
    vec3 sea=mix(vec3(.053,.294,.447),vec3(.026,.07,.164),night);
    return mix(mix(sea,air,.21),sky,smoothstep(-.084,-.021,ray.y));
}

void sky() {
    // Keep the full sky in the lighting probe. Outside the cutaway use a
    // quiet backdrop, continuous around the room even in the Builder view.
    if (AT_CUBEMAP_PASS || through_glass(POSITION,EYEDIR,1000.)) {
        COLOR=waterfront_sky(EYEDIR,SKY_COORDS,AT_CUBEMAP_PASS);
    } else {
        float height=smoothstep(-.84,.27,EYEDIR.y);
        vec3 day=mix(vec3(.015,.038,.077),vec3(.132,.303,.358),height);
        vec3 twilight=mix(vec3(.049,.042,.124),vec3(.354,.153,.211),height);
        vec3 backdrop=mix(day,twilight,sin(PI*evening));
        COLOR=mix(backdrop,vec3(.009,.021,.072),evening*evening);
    }
}
