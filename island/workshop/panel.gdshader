shader_type spatial;
render_mode unshaded, cull_back;

// The small appliance displays are indicators. They carry no simulated
// temperature, usage or connection readings. Only a real job drives pulse.
uniform int mode;
uniform float aspect;
uniform float pulse = 0.0;

float edge(vec2 p,vec2 a,vec2 b,float radius) {
    vec2 v=b-a;
    float d=length(p-a-v*clamp(dot(v,p-a)/max(dot(v,v),.0001),0.,1.));
    return 1.-smoothstep(radius-.013,radius+.013,d);
}
float rect(vec2 p,vec2 centre,vec2 half_size,float radius){
    vec2 q=abs(p-centre)-half_size+radius;
    return 1.-smoothstep(radius-.012,radius+.012,length(max(q,vec2(0.)))+min(max(q.x,q.y),0.));
}

void fragment(){
    vec2 p=UV*vec2(aspect,1.);
    vec3 bg=mix(vec3(.013,.042,.063),vec3(.025,.154,.177),UV.y);
    vec3 ice=vec3(.32,.92,.79);
    vec3 cream=vec3(1.,.945,.726);
    vec3 gold=vec3(.91,.52,.078);
    vec3 colour=bg;
    if(mode==0){
        vec2 q=p-vec2(.605,.5);
        q.x=abs(q.x);
        float paper=rect(q,vec2(0.),vec2(.402,.283),.073);
        float fold=edge(q,vec2(0.,.048),vec2(.395,-.235),.039);
        colour=mix(colour,ice,paper);
        colour=mix(colour,bg,paper*fold);
        for(int i=0;i<3;i++){
            float y=.288+.213*float(i);
            float x=i==1?1.845:1.689;
            colour=mix(colour,i==1?cream:gold,edge(p,vec2(1.245,y),vec2(x,y),.053));
        }
    } else if(mode==1){
        colour=mix(colour,vec3(.061,.486,.769),rect(p,vec2(.889,.5),vec2(.76,.384),.09));
        colour=mix(colour,gold,1.-smoothstep(.102,.119,length(p-vec2(1.238,.348))));
        float hills=min(.376+.673*abs(p.x-.588),.566+.631*abs(p.x-1.145));
        colour=mix(colour,ice,step(hills,p.y)*rect(p,vec2(.889,.5),vec2(.76,.384),.09));
        colour=mix(colour,cream,edge(p,vec2(.457,.538),vec2(.588,.394),.042));
        colour=mix(colour,cream,edge(p,vec2(.588,.394),vec2(.743,.521),.042));
    } else {
        for(int i=0;i<3;i++){
            vec2 c=vec2(.424,.245+.254*float(i));
            colour=mix(colour,ice,rect(p,c,vec2(.254,.089),.048));
            colour=mix(colour,bg,1.-smoothstep(.023,.036,length(p-c-vec2(.138,0.))));
        }
        float link=edge(p,vec2(.822,.5),vec2(1.55,.5),.034);
        link=max(link,edge(p,vec2(1.24,.245),vec2(1.24,.755),.034));
        for(int i=0;i<3;i++){
            float y=.245+.255*float(i);
            link=max(link,edge(p,vec2(1.24,y),vec2(1.76,y),.034));
            colour=mix(colour,gold,rect(p,vec2(1.981,y),vec2(.214,.083),.039));
        }
        colour=mix(colour,cream,link);
    }
    colour=mix(colour,cream,.75*smoothstep(.0,.04,pulse)*(1.-smoothstep(.015,.12,abs(UV.x-pulse))));
    ALBEDO=colour*1.18;
}
