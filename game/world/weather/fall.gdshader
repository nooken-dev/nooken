shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, blend_mix, unshaded, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://world/weather/field.gdshaderinc"

uniform bool snow=false;
uniform bool cutaway=false;
uniform float rain_speed=1.;
uniform float snow_speed=1.;
uniform float rain_size=1.;
uniform float snow_size=1.;
varying flat float opacity;
varying flat float spin;
varying flat float shimmer;

void vertex() {
    vec4 k=INSTANCE_CUSTOM;
    vec2 pos=field_position(k);
    float edge=field_weight(pos);
    float time=TIME*(snow ? snow_speed : rain_speed);
    float rate=snow ? .067+.062*k.w : rain_rate(k);
    float age=fract(time*rate+k.z);
    float high=(1.-age)*HEIGHT;
    // A gust leans the streaks. Each path still reaches its own fixed impact.
    vec2 slant=vec2(.137+.047*sin(time*.91+pos.y*.37),-.031);
    float phase=k.z*37.1+time*(.784+.469*k.w);
    vec2 wind=vec2(.0);
    if (snow) {
        wind=vec2(.42*sin(phase)+.141*cos(phase*.73),.292*sin(phase*.913));
        wind.x+=.5*sin(time*.39+pos.x*.24);
    }
    vec2 local=pos+wind-slant*high;
    float bottom=-.89*smoothstep(.0,.94,max(abs(local.x)-20.1,abs(local.y)-16.1));
    // A conservative shelter column includes the entire rain stroke or flake.
    // A hidden roof keeps its plan when the player walks underneath it.
    vec4 covered=field_cover(local);
    float y=bottom+high;
    float start=covered.r>.001 ? covered.r*8. : bottom;
    float size=fract(k.z*57.2+k.w*17.4);
    float visible_y=smoothstep(start+.017,start+(snow?.163:.277),y);
    vec3 view=(VIEW_MATRIX*vec4(local.x,y,local.y,1.)).xyz;
    float depth=-view.z;
    float range_fade=smoothstep(2.14,5.1,depth)*(1.-smoothstep(23.,41.,depth));
    float alpha=edge*visible_y*range_fade*smoothstep(.0,.054,age);
    // When a joined roof has been cut away, suppress the high drops directly
    // over it too. They can look like indoor rain from a steep build view.
    vec2 t=UV-.5;
    if (alpha<.001 || (cutaway && covered.a>.5)) {
        view=vec3(.0,.0,-1.);
        opacity=.0;
        spin=.0;
        shimmer=.0;
    } else if (snow) {
        float diameter=.026+.052*size*size;
        diameter*=.92+.144*sin(phase*1.64);
        view.xy+=t*diameter*snow_size;
        opacity=alpha*(.616+.342*size);
        spin=phase*1.14;
        shimmer=.73+.27*(.5+.5*sin(phase*.82));
    } else {
        vec3 axis=mat3(VIEW_MATRIX)*vec3(-slant.x,1.,-slant.y);
        vec2 across=normalize(vec2(axis.y,-axis.x)+vec2(.0001));
        float length_world=.121+.113*k.w+.047*size;
        float width_world=(.012+.011*size)*clamp(.67+depth*.037,.88,1.56);
        view+=axis*(-t.y*length_world*rain_size);
        view.xy+=across*t.x*width_world*rain_size;
        opacity=alpha*(.296+.228*size);
        spin=.0;
        shimmer=.78+.22*size;
    }
    VERTEX=view;
}

void fragment() {
    vec2 p=UV*2.-1.;
    if (snow) {
        float d=length(p);
        float angle=atan(p.y,p.x+.0001);
        float scallop=.056*cos((angle+spin)*6.);
        float bright=1.-smoothstep(.42,.94,d+scallop);
        vec3 pearl=mix(vec3(.919,.982,1.),vec3(.563,.794,.963),smoothstep(-.53,1.,p.y));
        ALBEDO=pearl*shimmer*(1.-.37*evening);
        ALPHA=opacity*bright;
    } else {
        float along=smoothstep(-1.,.18,p.y)*(1.-smoothstep(.68,.984,p.y));
        float middle=1.-smoothstep(.17,.96,abs(p.x));
        vec3 tint=mix(vec3(.594,.869,.978),vec3(.792,.936,1.),along);
        ALBEDO=tint*shimmer*(1.-.486*evening);
        ALPHA=opacity*middle*(.296+.704*along);
    }
}
