shader_type spatial;
render_mode skip_vertex_transform, unshaded, depth_draw_never, blend_mix, cull_disabled, shadows_disabled, fog_disabled;

// Sheets of inlet mist and tumbling leaves share a small world-space field.
// Each patch is tied to a stretch of the shoreline beyond the building grid.
uniform bool mist=false;
uniform float evening=.0;
uniform vec2 precipitation=vec2(.0);
varying flat vec4 key;
varying flat float life;

float hash_cell(ivec2 p) {
    vec3 f=fract(vec3(p.xyx)*vec3(.1093,.147,.126));
    f+=dot(f,f.zxy+31.41);
    return fract((f.x+f.z)*f.y);
}

float wisps(vec2 p) {
    ivec2 i = ivec2(floor(p));
    vec2 f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash_cell(i), hash_cell(i + ivec2(1,0)), f.x),
        mix(hash_cell(i + ivec2(0,1)), hash_cell(i + ivec2(1,1)), f.x), f.y);
}

void vertex() {
    key=INSTANCE_CUSTOM;
    vec3 center=MODEL_MATRIX[3].xyz;
    float phase=key.x*6.28318;
    vec2 quad=VERTEX.xy;
    if (mist) {
        center.y+=.31*sin(TIME*.237+phase);
        center.x+=1.568*sin(TIME*.109+phase);
        quad*=vec2(9.7+key.y*9.216,1.93+key.w*3.185);
        life=.783+.192*cos(TIME*.29+phase);
    } else {
        float age=fract(TIME*(.153+.079*key.w)+key.x);
        float swing=phase+TIME*2.732;
        float angle=phase+TIME*(1.263+1.746*key.y);
        center.y+=3.191*(1.-age)+.064*sin(swing*2.258);
        center.x+=.53*sin(swing)+.671*age;
        center.z+=.311*cos(.814*swing);
        quad*=vec2(.392+.692*abs(cos(swing)),1.)*(.093+.083*key.y);
        quad=mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)))*quad;
        life=smoothstep(.0,.171,age)*(1.-smoothstep(.762,.992,age));
        life*=1.-.7*precipitation.x-precipitation.y;
    }
    vec3 view=(VIEW_MATRIX*vec4(center,1.)).xyz;
    life*=smoothstep(1.24,4.313,-view.z)*(1.-smoothstep(42.,70.,-view.z));
    view.xy+=quad;
    VERTEX=life>.0001 ? view : vec3(.0,.0,-1.);
}

void fragment() {
    vec2 p=UV*2.-1.;
    if (mist) {
        float n=wisps(p*vec2(4.2,2.33)+vec2(TIME*.064,key.y*48.));
        float veil=(1.-smoothstep(.053,1.,length(p)+n*.173));
        ALBEDO=mix(vec3(.674,.849,.887),vec3(.153,.271,.448),evening);
        ALPHA=veil*life*(.121+.253*n);
    } else {
        vec2 q=vec2(abs(p.x),p.y);
        float center=abs(q.y-.13)*.428+q.x-.356;
        float ear=abs(q.x-.431)*.616+.621*abs(q.y-.517*q.x)-.222;
        float base=abs(q.x-.348)*.41+.711*abs(q.y+.47*q.x)-.141;
        float stem=max(q.x-.049,abs(q.y+.658)-.29);
        float dist=min(min(center,ear),min(base,stem));
        vec3 pigment=mix(vec3(.708,.071,.027),vec3(1.,.619,.076),key.z);
        ALBEDO=pigment*(.977-.791*evening)*(.796+.376*step(.0,p.x));
        ALPHA=life*(1.-smoothstep(-.052,.033,dist));
    }
}
