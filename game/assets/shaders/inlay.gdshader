shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
#include "res://world/weather/surface.gdshaderinc"
// One batched surface per room. Red and green encode material and colour.
// Blue/alpha carry the two edge masks, preserving curved walls of the path
// wherever a brush stroke joins or bends.
varying vec2 world_pos;
varying flat ivec4 pattern;
uniform float evening = 0.0;
float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031, .1030, .0973));
    q += dot(q, q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float cloud(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1)),f.x),f.y);
}
float bevel(vec2 v, vec2 half_s, float r){
    vec2 q=abs(v)-half_s+r;
    return min(max(q.x,q.y),0.)+length(max(q,vec2(0.)))-r;
}
float pebble(vec2 p){
    float seed=hash(floor(p));
    float sz = mix(.044,.18,fract(seed*15.3));
    vec2 q=fract(p)-.5 + vec2(fract(seed*31.2),fract(seed*12.72))*.47-.235;
    q.x+=q.y*.45;
    return (1.-smoothstep(sz-.017,sz+.024,length(q*vec2(.8,1.11))))*smoothstep(.42,.48,seed);
}
vec3 honey(vec2 p){
    float fleck=cloud(p*42.)*.04;
    vec3 dirt=mix(vec3(.595,.299,.116),vec3(.899,.65,.327),.3+.55*cloud(p*2.7));
    dirt*=.875+cloud(p*11.)*.152+fleck;
    vec2 skew=p*vec2(3.7,5.5);
    dirt*=1.+pebble(skew)*(.20-.41*hash(floor(skew)*.32));
    dirt*=1.0+(.39*pebble(p*8.)-.23*pebble(p*13.))*(1.-smoothstep(.015,.045,fwidth(p.x)));
    return dirt;
}
vec3 boards(vec2 p, int st){
    p.x*=.83;p.y*=3.;
    p.x+=mod(floor(p.y),3.)*.325;
    float id=hash(floor(p));
    vec2 uv=fract(p)-.5;
    float grain=cloud(p*vec2(2.45,4.1)+id*5.);
    float line=sin(uv.y*75.+grain*12.+sin(uv.x*7.)*1.6);
    float b=bevel(uv,vec2(.5),.036);
    float edge=smoothstep(-.011, .001,b);
    vec3 base=vec3(.57,.291,.116);
    if(st==0){base=vec3(.728,.454,.213);}
    if(st==1){base=vec3(.376,.177,.101);}
    if(st==4){base=vec3(.351,.51,.51);}
    if(st==5){base=vec3(.785,.71,.564);}
    base*=.838+.215*id + .12*(grain-.25)+.027*line;
    return base*(1.-.38*edge+.08*smoothstep(-.02,-.01,b)*(1.-edge));
}
vec3 cobble(vec2 p,int st){
    vec2 stretch=st==2?vec2(2.12,3.8):vec2(2.23,2.5);
    p*=stretch;
    p.x+=.5*mod(floor(p.y),2.);
    vec2 tile=floor(p);
    float id=hash(tile);
    vec2 uv=fract(p)-.5;
    float r=st==2?.059:.14;
    float corner=bevel(uv,vec2(.477),r)+.024*(cloud(p*8.)-.5);
    float inner=1.-smoothstep(-.019,.006,corner);
    vec3 base=mix(vec3(.44,.36,.274),vec3(.875,.724,.523),id);
    if(st==2){base=mix(vec3(.484,.151,.071),vec3(.804,.392,.189),id);}
    if(st==3){base=mix(vec3(.184,.214,.241),vec3(.44,.463,.42),id);}
    if(st==5){base=mix(vec3(.493,.598,.619),vec3(.823,.851,.813),id);}
    base*=1.+(.11*cloud(p*6.)-.042) + smoothstep(-.051,-.024,corner)*(.08-.41*uv.y);
    return mix(st==3?vec3(.106,.093,.068):vec3(.386,.279,.167),base,inner);
}
vec3 ceramic(vec2 p,int st){
    p*=2.;
    float check=mod(floor(p.x)+floor(p.y),2.);
    vec3 cream=vec3(.809,.674,.457);
    vec3 glaze=st==3?vec3(.654,.245,.242):vec3(.064,.253,.247);
    vec2 v=fract(p)-.5;
    float rim=smoothstep(-.018,.004,bevel(v,vec2(.492),.042));
    vec3 tile=mix(cream,glaze,check);
    float medallion=1.-smoothstep(.492,.528,abs(v.x)+abs(v.y));
    tile*=.9+.1*medallion+.056*hash(floor(p));
    return tile*(1.-.35*rim);
}
void vertex(){
    world_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
    pattern=ivec4(round(COLOR*255.));
}
void fragment(){
    vec2 p=world_pos;
    vec2 q=UV-.5;
    int st=pattern.y;
    bool road=pattern.x==1;
    vec3 col;
    if(road){
        bool left=(pattern.z & (q.x<0.?1:2))!=0;
        bool far_side=(pattern.z & (q.y<0.?4:8))!=0;
        vec2 edge=vec2(left?.84:.427,far_side?.84:.427);
        float d=bevel(q,edge,.277);
        float grain=cloud(p*15.)*.025+cloud(p*4.)*.062;
        if(st==0){d+=grain-.041;}
        if(d>0.)discard;
        if(st==0)col=honey(p);
        else if(st==4)col=boards(p,5);
        else col=cobble(p,st);
        col*=1.-.22*smoothstep(-.077,.0,d);
    }else{
        if(st==2||st==3)col=ceramic(p,st);
        else col=boards(p,st);
    }
    col=weather_surface(col,p,0.);
    ALBEDO=col;
    ROUGHNESS=road?.9:.66;
    EMISSION=col*.046*(1.-evening*.69);
}
