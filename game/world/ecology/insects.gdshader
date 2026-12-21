shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float dusk = 0.;
varying flat int pigment;

mat2 turn(float a) {
    return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}

void vertex() {
    // UV paint and joint labels come from scripts/ecology/insects.py.
    pigment = int(round(UV.x*32.));
    int joint = int(round(UV.y));
    if (pigment==1) COLOR.rgb *= INSTANCE_CUSTOM.rgb;
    float phase = dot(INSTANCE_CUSTOM.rgb,vec3(19.,31.,13.))+51.*length(MODEL_MATRIX[0].xyz);
    float side = sign(VERTEX.x);
    if (joint==1 || joint==2) {
        float step = TIME*(22.+3.*cos(phase))+phase+(joint==1 ? .0 : 3.14159);
        float foot = 1.-smoothstep(.004,.030,VERTEX.y);
        VERTEX.z += foot*.008*sin(step);
        VERTEX.y += foot*.005*max(0.,cos(step));
    } else if (joint==3) {
        float tip = smoothstep(.013,.064,abs(VERTEX.x));
        VERTEX.x += .006*tip*sin(TIME*5.6+phase+side);
        VERTEX.z += .005*tip*cos(TIME*3.3+phase+side);
    } else if (joint==4) {
        vec2 hinge = vec2(side*.014,.022);
        mat2 flap = turn(side*(.38+.65*sin(TIME*86.+phase)));
        VERTEX.xy = flap*(VERTEX.xy-hinge)+hinge;
        NORMAL.xy = flap*NORMAL.xy;
    } else if (joint==5 || joint==7) {
        // Unfold the shins at the knee before swinging the whole leg back.
        if (joint==7) {
            mat2 extend = turn(1.06*INSTANCE_CUSTOM.a);
            vec2 knee = vec2(.113,-.062);
            VERTEX.yz = extend*(VERTEX.yz-knee)+knee;
            NORMAL.yz = extend*NORMAL.yz;
        }
        mat2 kick = turn(-.44*INSTANCE_CUSTOM.a);
        vec2 hip = vec2(.049,-.015);
        VERTEX.yz = kick*(VERTEX.yz-hip)+hip;
        NORMAL.yz = kick*NORMAL.yz;
    } else if (joint==6) {
        vec2 stem = vec2(.0,.037);
        mat2 rock = turn(.08*sin(TIME*7.4+phase));
        VERTEX.xy = rock*(VERTEX.xy-stem)+stem;
        NORMAL.xy = rock*NORMAL.xy;
        VERTEX *= INSTANCE_CUSTOM.a;
    } else if (joint==8) {
        // Tuck the cricket's forefeet during a jump. Stay planted at rest.
        float fold = (1.-smoothstep(.004,.047,VERTEX.y))*INSTANCE_CUSTOM.a;
        VERTEX.yz += vec2(.018,-.023)*fold;
    }
}

void fragment() {
    ALBEDO = COLOR.rgb;
    ROUGHNESS = pigment==2 ? .24 : (pigment==1 ? .44 : .79);
    SPECULAR = pigment==2 ? .27 : .14;
    EMISSION = COLOR.rgb*(pigment==3 ? .64 : .12)*(1.-.78*dusk);
}
