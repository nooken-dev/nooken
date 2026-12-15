shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 ink:source_color=vec3(.95,1.,.97);
uniform float spacing=.5;
uniform vec2 full_size=vec2(38.,30.);
uniform bool stamp=false;
varying vec2 p;
void vertex(){p=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;}
float line(vec2 xy,float weight){
    vec2 d=abs(fract(xy-.5)-.5)/max(fwidth(xy),vec2(.00001));
    return 1.-smoothstep(weight-.6,weight+.65,min(d.x,d.y));
}
void fragment(){
    vec2 local=abs(UV-.5)*full_size;
    vec2 edge=full_size*.5-local;
    float d=min(edge.x,edge.y);
    if(stamp){
        float dash=step(.27,fract((local.x+local.y)*4.75));
        ALBEDO=ink*1.5;
        ALPHA=.32+(1.-smoothstep(.018,.038,d))*(.36+.28*dash);
    }else{
        float fine=line(p/spacing,.66);
        float bold=line(p/2.,1.01);
        float border=1.-smoothstep(.025,.052,d);
        float f=1.-smoothstep(.04,.22,length(fwidth(p)));
        ALBEDO=mix(ink,vec3(1.,.73,.28),border);
        ALPHA=min(.9,.18*fine*f+.19*bold+.74*border);
    }
}
