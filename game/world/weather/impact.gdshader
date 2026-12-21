shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, blend_mix, unshaded, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://world/weather/field.gdshaderinc"

uniform float rain_speed=1.;

varying flat float opacity;
varying flat float progress;
varying flat float ring;

void vertex() {
    vec4 k=INSTANCE_CUSTOM;
    vec2 pos=field_position(k);
    float part=VERTEX.z;
    ring=step(part,.5);
    float rate=rain_rate(k);
    // Age is the time since the same drop reached the lawn, in seconds.
    float elapsed=fract((TIME*rain_speed)*rate+k.z)/rate;
    float life=ring>.5 ? .347+.072*k.w : .136+.044*k.w;
    progress=clamp(elapsed/life,.0,1.);
    float wet=1.-field_cover(pos).b;
    float fade=field_weight(pos)*wet;
    if (abs(pos.x)>19.85 || abs(pos.y)>15.77) {
        fade=.0;
    }
    vec2 t=UV-.5;
    vec3 center=vec3(pos.x,.014,pos.y);
    vec3 view;
    if (ring>.5) {
        float diameter=(.072+.24*sqrt(progress))*(.64+.51*k.z);
        center.xz+=t*diameter;
        view=(VIEW_MATRIX*vec4(center,1.)).xyz;
        opacity=.517*fade*(1.-smoothstep(.13,1.,progress));
    } else {
        float sign_of=part<1.5 ? -1. : 1.;
        float angle=k.z*23.342+part*.553;
        vec2 path=sign_of*vec2(cos(angle),sin(angle));
        center.xz+=path*progress*(.069+.056*k.w);
        center.y+=progress*(1.-progress)*(.184+.167*k.w)*(.74+.23*part);
        view=(VIEW_MATRIX*vec4(center,1.)).xyz;
        view.xy+=t*vec2(.021,.032)*(1.-.52*progress);
        opacity=.73*fade*(1.-smoothstep(.526,1.,progress));
    }
    opacity*=smoothstep(1.6,3.3,-view.z)*(1.-smoothstep(12.4,20.,-view.z));
    if (opacity<.001) {
        view=vec3(.0,.0,-1.);
    }
    VERTEX=view;
}

void fragment() {
    vec2 p=UV*2.-1.;
    float d=length(p);
    float mask=1.-smoothstep(.25,1.,d);
    if (ring>.5) {
        float width=.108-.038*progress;
        float wave=abs(d-.68);
        float arc=1.-smoothstep(width*.224,width+.049,wave);
        mask=arc*(.546+.388*(.5+.5*sin(7.*(p.x+p.y))));
        mask+=.35*(1.-smoothstep(.021,.126,abs(d-.372)))*progress;
    }
    ALBEDO=mix(vec3(.827,.945,1.),vec3(.379,.664,.911),evening);
    ALPHA=mask*opacity*(1.-.368*evening);
}
