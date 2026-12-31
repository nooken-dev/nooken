shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/brushwork.gdshaderinc"

// Select the same six studio paint boxes as the rest of the furniture.
uniform vec4 dyes[21];
uniform float evening : hint_range(0.,1.) = 0.;
uniform vec3 needles = vec3(.0);
global uniform float nooken_bloom_emission;
instance uniform float drawer = 0.;
instance uniform bool lit = true;
instance uniform int contents = 0;
instance uniform float swivel = 0.;

varying vec3 point;
varying vec3 pigment;
varying flat int finish;

mat2 turn(float a) {
    return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}

void vertex() {
    point=VERTEX;
    finish=clamp(int(round(UV.x*32.)),0,26);
    const int swatch[27]=int[27](0,1,1,1,2,2,3,3,5,6,7,13,11,4,10,12,0,0,0,0,0,5,9,11,12,0,0);
    vec3 dye=dyes[swatch[finish]].rgb;
    // Keep transparent stains lighter than painted studio finishes.
    if (finish>=1 && finish<=7) {
        dye=pow(max(dye,vec3(.002)),vec3(.764));
    }
    pigment=COLOR.rgb*dye;
    int joint=int(round(-UV.y));
    if (joint>=1 && joint<=3) {
        mat2 spin=turn(-needles[joint-1]);
        vec2 pivot=vec2(.0,.39);
        VERTEX.xy=pivot+spin*(VERTEX.xy-pivot);
        NORMAL.xy=spin*NORMAL.xy;
    } else if (joint==4 || joint==5) {
        VERTEX.z+=drawer*(joint==4 ? .149 : .106);
    } else if (joint==6) {
        mat2 spin=turn(-swivel);
        VERTEX.xz=spin*VERTEX.xz;
        NORMAL.xz=spin*NORMAL.xz;
    } else if (joint>=7) {
        int tab=joint<12 ? joint-7 : joint-12;
        if (tab>=contents) {
            VERTEX=vec3(0.);
        } else {
            VERTEX.z+=drawer*(joint<12 ? .149 : .106);
        }
    } else if (UV.y>.001) {
        vec2 loc=MODEL_MATRIX[3].xz;
        float wave=TIME*1.91+VERTEX.y*2.35+dot(loc,vec2(.769,.333));
        VERTEX.x+=UV.y*(.014*sin(wave)+.005*cos(wave*2.18));
        VERTEX.z+=UV.y*.006*sin(wave*.847);
    }
}

void fragment() {
    vec3 c=pigment;
    vec3 p=point;
    float fill=.072;
    float rough=.678;
    float spec=.267;
    vec3 glow=vec3(0.);
    if (finish>=1 && finish<=7) {
        vec3 plank=finish==3 ? p.zyx : (finish==2 || finish==5 || finish==7 ? p.yxz : p);
        c*=stained_wood(vec2(plank.x,plank.y+plank.z*.78));
        rough=.541;
    } else if (finish==11) {
        METALLIC=.362;
        rough=.305;
        spec=.497;
        fill=.188;
    } else if (finish==12 || finish==23 || finish==15 || finish==18 || finish==24) {
        vec2 v=vec2(p.x+p.z*.774,p.y-p.z*.814);
        vec2 thread=v*771.;
        vec2 weave=(1.-smoothstep(vec2(.57),vec2(3.05),fwidth(thread)))*sin(thread);
        c*=1.+.046*(weave.x+weave.y)+.021*cos(v.x*57.+sin(33.*v.y));
        rough=.914;
        spec=.135;
        if (finish==12 || finish==23) {
            RIM=.298;
            RIM_TINT=.59;
        }
        if (finish==15) {
            vec2 cane=v*vec2(91.,177.);
            float wicker=sin(cane.x+cos(cane.y)*2.17)*cos(cane.y);
            c*=1.+.136*wicker*(1.-smoothstep(.39,2.659,fwidth(cane.y)));
        }
    } else if (finish==16) {
        vec4 leaves=texture(strokes,(p.xy+p.z*vec2(.77,-.62))*.61);
        float fresh=smoothstep(.14,.84,leaves.b+.23*(leaves.a-.5));
        c*=mix(vec3(.53,.72,.89),vec3(1.39,1.25,.76),fresh);
        glow=c*vec3(.39,.25,.07)*fresh*(1.-evening);
        rough=.86;
        spec=.093;
        fill=.189;
        RIM=.143;
        RIM_TINT=.738;
    } else if (finish==17) {
        rough=.866;
        spec=.157;
    } else if (finish==20) {
        glow=lit ? vec3(1.194,.524,.103)*(.78+evening*1.21+6.5*nooken_bloom_emission) : vec3(.0);
        rough=.436;
        spec=.376;
    } else if (finish==19 || finish==21 || finish==22) {
        rough=finish==19 ? .199 : .358;
        spec=.427;
        if (finish==21) {
            c*=.96+.046*cos(p.y*99.+sin(11.89*p.x));
        }
    } else if (finish==25) {
        float ripple=sin(p.x*39.+sin(113.*p.y)*2.518);
        c*=1.+.057*ripple;
    } else if (finish==26) {
        c*=stained_wood(vec2(p.x,p.y+p.z*.78));
    }
    ALBEDO=c;
    EMISSION=glow+fill*c*(1.-evening*.61);
    SPECULAR=spec;
    ROUGHNESS=rough;
}
