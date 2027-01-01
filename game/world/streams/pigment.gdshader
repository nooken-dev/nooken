shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://world/weather/surface.gdshaderinc"
global uniform float nooken_vertex_wind;
global uniform vec2 nooken_wind_heading;
uniform float evening=0.;
varying vec3 world;
varying flat int tag;
varying flat float seed;

void vertex() {
    vec3 center=MODEL_MATRIX[3].xyz;
    tag=int(round(UV.x*32.));
    seed=wx_seed(center.xz+.4);
    world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    if (UV.y>.001) {
        float t=TIME*1.642+dot(center.xz,vec2(.762,.448));
        vec3 breeze=vec3(.021*sin(t)+.013*sin(1.624*t),.002*cos(t),.016*cos(1.177*t));
        breeze.xz = nooken_wind_heading * breeze.x + vec2(-nooken_wind_heading.y,nooken_wind_heading.x) * breeze.z;
        VERTEX+=transpose(mat3(MODEL_MATRIX))*breeze*(UV.y*nooken_vertex_wind);
    }
    if (tag==12 || tag==14 || tag==15) NORMAL=normalize(NORMAL+vec3(.0,.443,.0));
}

void fragment() {
    vec3 pigment=COLOR.rgb;
    float rough=.784;
    float spec=.168;
    float fill=.089;
    if (tag==1 || tag==3) {
        vec2 p=tag==1?world.xz:world.zx;
        float broad=wx_cloud(p*vec2(4.83,13.06));
        float grain=sin(246.7*p.y+8.36*broad+2.7*sin(9.59*p.x));
        float fade=1.-smoothstep(.003,.019,fwidth(p.y));
        pigment*=.682+.155*broad+.117*seed+.061*grain*fade;
        pigment*=.74+.26*smoothstep(.025,.074,world.y);
        pigment=weather_surface(pigment,world.xz,.0);
        rough=.647;
    } else if (tag==7) {
        rough=.384;
        spec=.436;
        METALLIC=.366;
    } else if (tag==11 || tag==17) {
        float grain=wx_cloud(world.xz*24.);
        float wet=1.-smoothstep(.011,.039,world.y+.009*grain);
        pigment*=mix(vec3(1.),vec3(.467,.588,.642),wet)*(.826+.19*seed+.189*grain);
        pigment=weather_surface(pigment,world.xz,.11);
        rough=.831-.49*wet-.18*precipitation.x;
    } else if (tag==12 || tag==15) {
        pigment*=mix(vec3(.813,.872,.69),vec3(1.109,1.137,1.09),seed);
        pigment*=.734+.32*smoothstep(.0,.095,world.y);
        fill=.166;
    } else if (tag==14) {
        pigment*=mix(vec3(1.22,.943,.855),vec3(.961,1.13,1.25),seed);
        fill=.282;
    }
    if (precipitation.y>.01 && tag!=1 && tag!=3 && tag!=11 && tag!=17) {
        float exposed=1.-textureLod(weather_cover,world.xz/48.+.5,.0).g;
        pigment=mix(pigment,vec3(.698,.865,.948),precipitation.y*.327*exposed);
    }
    ALBEDO=pigment;
    EMISSION=pigment*fill*(1.-.72*evening);
    ROUGHNESS=rough;
    SPECULAR=spec;
}
