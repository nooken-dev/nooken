shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, fog_disabled;
#include "res://plugins/host/location/waterfront/atmosphere.gdshaderinc"

varying vec2 pane;
varying vec3 position;
uniform float rainfall_speed = 1.;

void vertex() {
    position=(MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
    pane=vec2(dot(normalize(MODEL_MATRIX[0].xyz),position),position.y);
}

void fragment() {
    float glancing=1.-abs(dot(VIEW,NORMAL));
    float reflection=fract(pane.x*.365-pane.y*.13+VIEW.x*.22);
    float glint=smoothstep(.73,.749,reflection)-smoothstep(.834,.855,reflection);
    float edge=1.-smoothstep(.0,.11,min(pane.y-.413,2.56-pane.y));
    vec3 tint=mix(vec3(.65,.934,1.),vec3(.18,.33,.57),evening);
    float a=.036+glancing*glancing*.24+glint*.062+edge*.053;
    if (weather==1) {
        vec2 grid=pane*vec2(8.6,2.63);
        float speed=hash_cell(vec2(floor(grid.x),.6));
        grid.y+=TIME*rainfall_speed*(.37+speed*1.2);
        float seed=hash_cell(floor(grid));
        vec2 d=fract(grid)-.5;
        d.x+=.27*(seed-.5);
        float beads=1.-smoothstep(.062,.14,length(d*vec2(1.,2.34)));
        float trail=(1.-smoothstep(.011,.056,abs(d.x)))*smoothstep(.0,.13,d.y)*(1.-smoothstep(.13,.44,d.y));
        a+=step(.58,seed)*(.31*beads+.14*trail);
    } else if (weather==2) {
        float height=.48+.016*sin(pane.x*6.)+.01*sin(pane.x*24.);
        float frost=1.-smoothstep(height-.02,height+.034,pane.y);
        tint=mix(tint,vec3(.89,.96,1.)*(1.-evening*.52),frost);
        a+=frost*.79;
    }
    ALBEDO=tint;
    ALPHA=clamp(a,0.,.95);
}
