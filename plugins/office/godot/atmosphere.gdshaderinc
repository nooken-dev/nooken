// Shared linear colors for the air at the horizon and the distant buildings.
uniform float evening = 0.;
uniform int weather = 0;
uniform vec3 sun_dir = vec3(.39,.37,-.84);
uniform vec3 sunlight : source_color = vec3(1.,.88,.68);
uniform vec3 mist : source_color = vec3(.78,.88,1.);
uniform vec2 visibility = vec2(16.,104.);
uniform float haze = .87;

float hash_cell(vec2 p) {
    vec3 q=fract(p.xyx*vec3(.1137,.0973,.1031));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}

vec3 horizon(vec3 ray) {
    float afterglow = sin(PI*evening);
    float facing = max(.0, dot(ray,sun_dir));
    vec3 air = mix(vec3(.534,.804,1.15),vec3(.036,.089,.218),evening*evening);
    air = mix(air,vec3(1.37,.491,.31),afterglow*(.52+.45*facing));
    air += vec3(1.,.62,.29)*pow(facing,7.)*(1.-evening)*.58;
    return mix(air,mist,weather==0 ? .18 : .82);
}
