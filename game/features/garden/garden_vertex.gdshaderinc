// Draw the same silhouette for the painted mesh and the cutaway depth pass.
instance uniform float personal_time = -1.;
global uniform float nooken_vertex_wind;
global uniform vec2 nooken_wind_heading;
#include "res://world/regions/foliage.gdshaderinc"

varying vec3 local;
varying flat int tag;

mat2 spin(float a) {
    return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}

void vertex() {
    local=VERTEX;
    grove=grove_seed(MODEL_MATRIX[3].xz);
    vec3 anchor=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    float instance_phase=dot(MODEL_MATRIX[3].xz,vec2(.817,.316));
    tag=int(round(UV.x*32.));
    float flex=UV.y;
    if (flex < -.5) {
        // A common axle for the sailcloth, spars, rivets and hub.
        float a=TIME*.711+.148*sin(TIME*.75+instance_phase)+instance_phase;
        vec2 pivot=vec2(0.,2.);
        VERTEX.xy=pivot+spin(a)*(VERTEX.xy-pivot);
        NORMAL.xy=spin(a)*NORMAL.xy;
    } else if (tag==26) {
        // The baked petal starts at the same pivot for every trajectory.
        float age=fract(TIME*(.11+.042*fract(flex*47.1))+flex+.39*instance_phase);
        float angle=flex*125.47+age*2.216;
        float distance_out=.629+.761*fract(flex*143.28);
        float tumble=angle+age*12.94;
        vec3 p=VERTEX-vec3(0.,1.37,0.);
        p*=smoothstep(0.,.064,age)*(1.-smoothstep(.817,.998,age));
        p.xz=spin(angle)*p.xz;
        p.xy=spin(tumble)*p.xy;
        NORMAL.xz=spin(angle)*NORMAL.xz;
        NORMAL.xy=spin(tumble)*NORMAL.xy;
        VERTEX=p+vec3(distance_out*cos(angle)+.159*sin(tumble),2.53*(1.-age)+.061*cos(angle*3.1)+.064,
                      distance_out*sin(angle)+.173*cos(tumble));
    } else if (tag==25) {
        // Short ballistic arcs where the little stream hits the pond.
        float age=fract(TIME*(1.46+.611*fract(5.17*flex))+flex+instance_phase);
        vec3 offset=VERTEX-vec3(-.323,.229,-.313);
        offset*=1.-smoothstep(.731,1.,age);
        VERTEX=vec3(-.323,.229,-.313)+offset;
        VERTEX.x+=(fract(flex*17.494)-.5)*(.462+.29*age);
        VERTEX.z+=.431*age*fract(15.241*flex)+.014;
        VERTEX.y+=(.31+.509*fract(flex*8.61))*age*(1.-age);
    } else if (tag==24) {
        VERTEX.x+=.009*sin(TIME*4.84+local.y*21.+local.z*12.);
        VERTEX.y+=.013*sin(TIME*6.3+local.x*27.+local.z*13.4);
    } else if (flex>.001) {
        float a=TIME*1.754+dot(anchor.xz,vec2(.729,.542));
        vec3 wind=vec3(.035*sin(a)+.018*sin(1.742*a), .005*cos(a*1.7), .021*cos(a*1.081));
        wind.xz = nooken_wind_heading * wind.x + vec2(-nooken_wind_heading.y,nooken_wind_heading.x) * wind.z;
        VERTEX+=transpose(mat3(MODEL_MATRIX))*wind*(flex*nooken_vertex_wind);
    }
    if (tag==12 || tag==15 || tag==27) {
        NORMAL=normalize(NORMAL+vec3(0.,.276,0.));
    }
}
