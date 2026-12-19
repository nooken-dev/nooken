shader_type spatial;
render_mode skip_vertex_transform, blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Opaque, tessellated sea. Follow its two swells with a translucent silhouette
// on the water, so fish are hidden behind every pier post and passing boat.
uniform vec2 walker=vec2(.0);
uniform float dusk=.0;
uniform float weather=.0;
uniform float wave_speed=1.;
uniform float wave_height=1.;
uniform float fish_speed=1.;
varying vec2 body;
varying flat float phase;
varying flat float visibility;
varying flat float depth;

void vertex() {
    vec4 k=INSTANCE_CUSTOM;
    vec2 center=MODEL_MATRIX[3].xz;
    vec2 across=normalize(MODEL_MATRIX[0].xz);
    vec2 outward=normalize(MODEL_MATRIX[2].xz);
    float a=TIME*fish_speed*(.51+.078*k.x)+k.x*62.831853+k.z*.36;
    float near=1.-smoothstep(2.62,5.13,distance(walker,center));
    float tail=TIME*fish_speed*(7.47+2.14*k.w)+13.63*k.z;
    float sweep=1.45+sin(k.w*37.16)*.238;
    float arc=.64-.17*k.z;
    vec2 direction=normalize(across*(sweep*cos(a))-outward*(arc*sin(a)));
    float lane=(k.z-.5)*.887;
    vec2 fish=center+across*(sweep*sin(a)+lane*.55)+outward*(arc*cos(a)+lane+.544*near);
    float pace=sin(a*2.+k.z);
    fish+=direction*(.044*pace+.016*sin(tail));
    body=VERTEX.xz*2.;
    phase=tail+.96*pace;
    float length_fish=mix(.409,.736,k.y);
    vec2 perpendicular=vec2(-direction.y,direction.x);
    vec2 sea=fish+length_fish*(direction*.5*body.x+perpendicular*.318*body.y);
    float wave=wave_height*(.047*sin(TIME*wave_speed*1.42+dot(sea,vec2(.41,.69)))+.014*sin(TIME*wave_speed*.67+sea.x*.83));
    vec3 p=vec3(sea.x,MODEL_MATRIX[3].y+.024+wave,sea.y);
    vec3 view=(VIEW_MATRIX*vec4(p,1.)).xyz;
    VERTEX=view;
    depth=.5+.5*sin(a*1.82+k.w*18.63);
    visibility=(1.-smoothstep(10.5,19.,-view.z))*(.51+.19*k.y);
    visibility*=1.-.57*dusk-.22*weather;
}

float ellipse(vec2 p,vec2 radius,float edge) {
    return 1.-smoothstep(1.-edge,1.+edge,length(p/radius));
}

void fragment() {
    vec2 p=body;
    float flex=1.-smoothstep(-.97,.53,p.x);
    p.y+=.32*flex*flex*sin(phase+3.6*p.x);
    float edge=.148+.129*depth;
    float taper=mix(.47,1.,smoothstep(-.536,.428,p.x));
    float belly=ellipse(p-vec2(.169,.0),vec2(.684,.426*taper),edge);
    float neck=ellipse(p-vec2(-.418,.0),vec2(.274,.109),edge);
    vec2 fin=vec2(p.x-.087,abs(p.y)-.387);
    fin.x+=.66*fin.y;
    float fins=ellipse(fin,vec2(.139,.183),edge+.126);
    vec2 tail=vec2(p.x+.682,abs(p.y)-.124);
    tail.x+=.82*tail.y;
    float fork=ellipse(tail,vec2(.116,.201),edge+.067);
    float mask=max(max(belly,neck),max(.842*fins,fork));
    float glint=ellipse(p-vec2(.29,.093),vec2(.297,.069),.41);
    vec3 ink=mix(vec3(.001,.045,.078),vec3(.019,.149,.198),depth);
    ink+=vec3(.063,.136,.12)*glint*max(.0,sin(phase*.33));
    ALBEDO=ink*(1.-.73*dusk);
    ALPHA=mask*visibility*(.95-.31*depth);
}
