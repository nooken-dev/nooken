uniform int region_id = 0;

vec3 grass_tone(vec3 original, float amount) {
    if (region_id==1) return mix(vec3(.063,.33,.119),vec3(.322,.57,.107),amount);
    if (region_id==2) return mix(vec3(.066,.223,.121),vec3(.169,.417,.153),amount);
    if (region_id==3) return mix(vec3(.269,.298,.057),vec3(.549,.421,.097),amount);
    if (region_id==4) return mix(vec3(.043,.167,.111),vec3(.153,.313,.157),amount);
    return original;
}

vec3 sand_tone(vec3 original, vec2 p, float wet, float grain) {
    if (region_id==0) return original;
    vec3 polished=vec3(.92,.716,.453);
    vec3 soaked=vec3(.847,.479,.28);
    if (region_id==2) {
        polished=vec3(.517,.528,.482);
        soaked=vec3(.234,.306,.329);
    } else if (region_id==3) {
        polished=vec3(.689,.407,.212);
        soaked=vec3(.429,.216,.101);
    } else if (region_id==4) {
        polished=vec3(.291,.349,.343);
        soaked=vec3(.106,.141,.194);
    }
    vec2 tile=p*(region_id==1?3.2:6.2);
    vec2 id=floor(tile);
    float h=paint_seed(id);
    vec2 q=fract(tile)-.5+(fract(h*vec2(79.92,21.87))-.5)*.456;
    q.y*=1.067+.81*h;
    float speck=1.-smoothstep(.071,.16,length(q));
    float sharp=1.-smoothstep(.118,.497,length(fwidth(tile)));
    vec3 color=mix(polished,soaked,wet)*grain;
    return color*(1.+sharp*speck*(.678*fract(h*3.898)-.296)*step(.381,h));
}

// Scattered five-lobed maple imprints under the trees. All leaf edges sample
// world coordinates, so orbiting around a planted tree never moves its litter.
vec3 maple_litter(vec3 original, vec2 p) {
    if (region_id!=3) return original;
    vec2 field=p*1.91;
    vec2 key=floor(field);
    float h=paint_seed(key);
    vec2 pivot=fract(h*vec2(25.231,94.37));
    vec2 local=fract(field)-.5+.49*(pivot-.5);
    vec2 tilt=normalize(pivot-.508);
    vec2 q=mat2(tilt,vec2(-tilt.y,tilt.x))*local*mix(4.5,7.15,h);
    vec2 leaf=vec2(abs(q.x),q.y);
    float center=max(abs(leaf.y-.11)*.47+.99*leaf.x-.29,-leaf.y-.289);
    float left=max(abs(leaf.x-.237)*.586+.597*abs(leaf.y-.754*leaf.x)-.212,leaf.x-.538);
    float low=max(abs(leaf.x-.243)*.413+.711*abs(leaf.y+.403*leaf.x)-.14,leaf.x-.438);
    float stem=max(leaf.x-.031,abs(leaf.y+.28)-.252);
    float shape=min(min(center,stem),min(left,low));
    float blur=clamp(fwidth(shape)*.621,.016,.168);
    float fade=1.-smoothstep(.089,.259,length(fwidth(field)));
    float mask=(1.-smoothstep(-blur,blur,shape))*step(.749,h)*fade;
    vec3 tone=mix(vec3(.743,.091,.026),vec3(.967,.54,.057),fract(73.87*h));
    return mix(original,tone,mask*.758);
}
