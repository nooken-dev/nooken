shader_type spatial;
render_mode unshaded, skip_vertex_transform, depth_draw_never, shadows_disabled, fog_disabled, cull_disabled;
#include "res://plugins/host/location/waterfront/glazing.gdshaderinc"
uniform bool snow = false;
uniform float speed = 1.;
uniform float size_scale = 1.;
uniform float evening = 0.;
varying flat float opacity;
varying vec3 to_drop;

void vertex() {
    vec4 seed=INSTANCE_CUSTOM;
    float side=floor(seed.x*4.);
    vec2 outwards=side<2. ? vec2(0.,side==0.?-1.:1.) : vec2(side==2.?-1.:1.,0.);
    float t=TIME*speed;
    float y=10.-fract(seed.y+t*(snow ? .042 : .458)*(.86+.42*seed.w))*23.;
    float offset=.45+pow(seed.z,1.33)*13.;
    float span=fract(seed.x*4.)-.5;
    vec2 at=outwards*(vec2(16.08,12.08)+offset);
    at+=outwards.yx*span*(outwards.x==0. ? 38. : 30.);
    // Confine wind to the exterior. Never draw a near-side curtain between
    // a cutaway camera and the player, even when zoomed out in Builder.
    at+=outwards.yx*(snow ? .49*sin(t*1.42+seed.w*54.) : -.123*y);
    vec3 view=(VIEW_MATRIX*vec4(at.x,y,at.y,1.)).xyz;
    float exposed=dot(CAMERA_POSITION_WORLD.xz,outwards)-dot(vec2(16.,12.),abs(outwards));
    float alpha=(1.-smoothstep(-1.,0.,exposed))*smoothstep(1.5,4.,-view.z);
    vec2 q=UV-.5;
    if (snow) {
        view.xy+=q*(.038+.088*seed.w)*size_scale;
    } else {
        vec3 axis=mat3(VIEW_MATRIX)*vec3(-outwards.y*.123,1.,-outwards.x*.123);
        view+=axis*q.y*(.22+.22*seed.w)*size_scale;
        view.xy+=normalize(vec2(axis.y,-axis.x)+vec2(.0001))*q.x*.025*size_scale;
    }
    opacity=alpha*(.72+.28*seed.w);
    to_drop=mat3(INV_VIEW_MATRIX)*view;
    VERTEX=view;
}

void fragment() {
    if (!through_glass(CAMERA_POSITION_WORLD,to_drop,1.)) discard;
    vec2 point=UV*2.-1.;
    float shape=snow ? 1.-smoothstep(.28,1.,length(point)) :
        (1.-smoothstep(.04,1.,abs(point.x)))*(1.-point.y*point.y);
    ALBEDO=mix(vec3(.93,.986,1.),vec3(.439,.66,.945),evening*.78);
    ALPHA=opacity*shape*(snow ? .96 : .72);
}
