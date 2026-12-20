shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform float dusk = .0;
uniform float motion_speed = 1.;
instance uniform vec3 fore : source_color = vec3(1.,.55,.12);
instance uniform vec3 hind : source_color = vec3(1.,.81,.36);
instance uniform float phase=.0;
instance uniform float rest=.0;
varying flat int pigment;
varying float flash;

void vertex() {
    pigment=int(round(UV.x*32.));
    int group=int(round(UV.y));
    flash=.0;
    if (group==3 || group==4) {
        float speed=29.7+1.7*fract(phase*.617);
        float beat=TIME*motion_speed*speed+phase+1.8*sin(TIME*motion_speed*2.15+phase);
        float flick=sin(beat)+.11*sin(beat*2.);
        float fan=smoothstep(.78,.98,sin(TIME*motion_speed*.71+phase));
        float a=mix(.436+.797*flick,1.27-.68*fan,rest);
        a+=.066*cos(beat)*(1.-rest)*smoothstep(.02,.101,abs(VERTEX.x));
        flash=.37*(.5+.5*cos(2.6*a));
        a*=group==3 ? -1. : 1.;
        mat2 flap=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
        VERTEX.xy=flap*VERTEX.xy;
        NORMAL.xy=flap*NORMAL.xy;
    }
}

void fragment() {
    vec3 color=COLOR.rgb;
    if (pigment==8) color*=fore;
    if (pigment==9) color*=hind;
    ALBEDO=color;
    ROUGHNESS=.857;
    EMISSION=color*(.158+flash)*(1.-.849*dusk);
}
