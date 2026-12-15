shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 dye : source_color = vec3(.06,.51,.43);
uniform vec3 trim : source_color = vec3(.71,.32,.24);
uniform vec3 bloom : source_color = vec3(1.,.39,.46);
uniform vec3 sakura : source_color = vec3(1.,.64,.68);
uniform vec3 sunpetal : source_color = vec3(1.,.74,.13);
uniform vec3 paving : source_color = vec3(.78,.76,.72);
uniform vec3 foliage = vec3(1.);
uniform float island_time : hint_range(0.,1.) = 0.;
instance uniform float personal_time = -1.;
#include "res://regions/foliage.gdshaderinc"

varying vec3 local;
varying flat int tag;

float seed(vec2 v) {
    vec3 k = fract(v.xyx*vec3(.1031,.103,.0973));
    k += dot(k, k.yzx+33.33);
    return fract((k.x+k.y)*k.z);
}

float grain(vec2 p) {
    vec2 i=floor(p);
    vec2 t=fract(p);
    t=t*t*(3.-2.*t);
    return mix(mix(seed(i),seed(i+vec2(1.,0.)),t.x),
               mix(seed(i+vec2(0.,1.)),seed(i+vec2(1.)),t.x),t.y);
}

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
        VERTEX+=transpose(mat3(MODEL_MATRIX))*wind*flex;
    }
    if (tag==12 || tag==15 || tag==27) {
        NORMAL=normalize(NORMAL+vec3(0.,.276,0.));
    }
}

// A painted koi under the water highlights. Each follows the tangent to a
// separate elliptical path, with a flexible tail and paired translucent fins.
vec3 fish(vec3 water, vec2 point, float phase, vec2 radii, float size, float offset, vec3 coat) {
    vec2 p=radii*vec2(cos(phase),sin(phase));
    vec2 direction=normalize(radii*vec2(-sin(phase),cos(phase)));
    vec2 cross_stream=vec2(-direction.y,direction.x);
    vec2 rel=point-p;
    vec2 uv=vec2(dot(rel,direction),dot(rel,cross_stream))/size;
    float wag=sin(TIME*4.3+offset+uv.x*14.);
    float tail=1.-smoothstep(-.189,.093,uv.x);
    uv.y += .038*tail*wag;
    float edge=max(.004,.63*fwidth(uv.x));
    float body=length((uv-vec2(.019,.0))/vec2(2.47,1.))-.061-.036*uv.x;
    float fin=length((vec2(uv.x,abs(uv.y))-vec2(.042,.063))/vec2(1.49,1.))-.028;
    float fork=abs(uv.y)-.022-.646*(-.117-uv.x);
    float cleft=.029*(1.-smoothstep(.0,.048,abs(uv.y)));
    float tip=max(fork,max(uv.x+.093,-.244-uv.x+cleft));
    float scales=1.-smoothstep(-edge,edge,body);
    float tail_and_fins=1.-smoothstep(-edge,edge,min(fin,tip));
    vec3 ivory=vec3(.944,.843,.658);
    float fleck=grain((uv+offset)*19.);
    vec3 pigment=mix(ivory,coat,smoothstep(.36,.507,fleck+.22*sin(uv.x*57.3)));
    pigment=mix(pigment,vec3(.047,.078,.087),smoothstep(.79,.872,fleck)*.927);
    float eye=length(vec2(uv.x-.106,abs(uv.y)-.037));
    pigment=mix(pigment,vec3(.019,.057,.061),1.-smoothstep(.006,.012,eye));
    float shade=1.-smoothstep(.009,.043,body);
    water*=1.-.148*shade;
    water=mix(water,ivory,.591*tail_and_fins);
    return mix(water,pigment,scales*.93);
}

vec3 pond(vec2 uv) {
    float t=TIME*.883;
    vec2 p=uv-vec2(.0,.061);
    float depth=length(p*vec2(.741,.977));
    float ripples=grain(p*vec2(4.,14.)+vec2(-.43,t*.772));
    float rim=smoothstep(.496,.969,depth);
    vec3 lake=mix(vec3(.021,.273,.319),vec3(.126,.511,.432),rim);
    lake*=1.-.268*smoothstep(.814,1.011,depth);
    p.y+=.009*rim*sin(t*1.79+p.x*17.)+.009*ripples;
    lake=fish(lake,p,t*.449+.54,vec2(.728,.527),1.12,1.76,vec3(.974,.139,.027));
    lake=fish(lake,p,t*.449+2.49,vec2(.721,.442),.977,4.831,vec3(1.,.477,.019));
    lake=fish(lake,p,t*.449+4.692,vec2(.475,.351),.878,6.314,vec3(.879,.077,.028));
    float distance_out=length((uv-vec2(-.323,-.313))*vec2(.663,1.));
    float arc=fract(distance_out*2.86-t*.761+sin(p.x*7.+p.y*9.)*.036);
    float crest=(1.-smoothstep(.009,.059,abs(arc-.46)))*(1.-smoothstep(.116,1.303,distance_out));
    float foam=1.-smoothstep(.101,.214,distance_out-.046*ripples);
    float gloss=smoothstep(.782,.946,ripples);
    lake+=vec3(.219,.283,.294)*crest+vec3(.162,.221,.203)*gloss;
    lake+=vec3(.012,.028,.023)*sin(ripples*9.+t*.39);
    return mix(lake,vec3(.887,.975,.849),foam*.776);
}

void fragment() {
    float evening=personal_time<0. ? island_time : personal_time;
    vec3 p=local;
    vec2 q=p.xy + p.z*vec2(.586,-.713);
    vec3 color=COLOR.rgb;
    float gloss=.211;
    float rough=.784;
    float fill=.073;
    vec3 glow=vec3(0.);
    if (tag>=1 && tag<=3) {
        vec2 g=tag==1 ? vec2(p.x,p.y+p.z) : (tag==2 ? vec2(p.y,p.x+p.z) : vec2(p.z,p.x+p.y));
        float curve=grain(g*vec2(2.7,13.));
        float streak=sin(g.y*97.+curve*6.+sin(g.x*5.13));
        color*=.935+.147*curve+.049*streak;
    } else if (tag==4 || tag==6 || tag==16) {
        color*=tag==6 ? trim : dye;
        color*=.961+.089*grain(q*11.6);
        rough=tag==16 ? .928 : .589;
        fill=tag==16 ? .137 : .073;
    } else if (tag==5 || tag==11 || tag==17) {
        color*=.904+.144*grain(q*8.7)+.059*grain(q*36.);
        if (tag==5) {
            color*=paving;
        } else if (tag==17) {
            float wet=1.-smoothstep(.197,.267,p.y+.023*grain(q*21.));
            color*=mix(vec3(1.),vec3(.52,.667,.721),wet);
            rough-=.322*wet;
        }
    } else if (tag==7) {
        METALLIC=.331;
        gloss=.584;
        fill=.233;
        rough=.34;
    } else if (tag==8 || tag==9) {
        glow=tag==8 ? mix(color*.141,vec3(1.28,.504,.083),evening) :
                         vec3(1.06,.45,.095)*(.37+evening*1.871);
        rough=.327;
        gloss=.33;
    } else if (tag==12 || tag==15) {
        color=region_leaves(color*foliage)*(.919+.17*grain(q*11.));
        fill=.159;
        gloss=.14;
    } else if (tag==14 || tag==26 || tag==27 || tag==28 || tag==31) {
        vec3 petals=tag==31 ? mix(sakura,vec3(1.),.489) : sakura;
        if (region_id==3 && canopy>2.5) {
            petals=mix(petals,vec3(1.,.273,.065),.703);
        }
        color*=tag==14 ? bloom : (tag==28 ? sunpetal : petals);
        color*=.943+.132*grain(q*9.4);
        fill=tag==26 ? .43 : .196;
        gloss=.195;
    } else if (tag==23) {
        color=pond(p.xz);
        rough=.387;
        gloss=.33;
        fill=.208;
    } else if (tag==24 || tag==25) {
        float streak=grain(p.xy*vec2(21.,7.)+vec2(p.z*6.3,TIME*5.3));
        float froth=1.-smoothstep(.219,.406,p.y);
        color=mix(vec3(.09,.657,.814),vec3(.917,.985,.975),clamp(froth+smoothstep(.38,.92,streak),0.,1.));
        if (tag==25) {
            color=COLOR.rgb;
        }
        fill=.241;
        rough=.233;
    } else if (tag==30) {
        vec2 tablecloth=p.xz*5.473;
        vec2 check_mix=smoothstep(vec2(.446),vec2(.484),fract(tablecloth));
        float both=.107+.337*(check_mix.x+check_mix.y)+.201*check_mix.x*check_mix.y;
        color*=mix(vec3(1.),dye,both);
        rough=.951;
    }
    ALBEDO=color;
    EMISSION=glow+color*fill*(1.-.813*evening);
    ROUGHNESS=rough;
    SPECULAR=gloss;
}

