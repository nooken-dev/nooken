shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://world/weather/surface.gdshaderinc"
#include "res://assets/shaders/brushwork.gdshaderinc"
#include "res://assets/shaders/ground_detail.gdshaderinc"
uniform vec2 room_extent = vec2(0.);
// One batched surface per room. Red and green encode material and colour.
// Blue/alpha carry the two edge masks, preserving curved walls of the path
// wherever a brush stroke joins or bends.
varying vec2 world_pos;
varying flat ivec4 pattern;
uniform float evening = 0.0;
#include "res://assets/shaders/paint_noise.gdshaderinc"
float bevel(vec2 v, vec2 half_s, float r){
    vec2 q=abs(v)-half_s+r;
    return min(max(q.x,q.y),0.)+length(max(q,vec2(0.)))-r;
}
float pebble(vec2 p, float footprint){
    float seed=paint_seed(floor(p));
    float sz = mix(.044,.18,fract(seed*15.3));
    vec2 q=fract(p)-.5 + vec2(fract(seed*31.2),fract(seed*12.72))*.47-.235;
    q.x+=q.y*.45;
    float aa=max(.0205,.47*footprint);
    float radius=sz+.0035;
    float cover=1.-smoothstep(radius-aa,radius+aa,length(q*vec2(.8,1.11)));
    return cover*smoothstep(.42,.48,seed)*min(1.,radius/aa);
}
vec3 honey(vec2 p, vec2 pixel){
    float fleck=paint_noise(p*42.)*.04;
    vec3 dirt=mix(vec3(.339,.219,.075),vec3(.736,.571,.257),.21+.59*paint_noise(p*1.36)+.19*paint_noise(p*vec2(3.,8.)));
    dirt*=.83+paint_noise(p*vec2(5.,15.))*.184+fleck;
    vec2 skew=p*vec2(3.7,5.5);
    float span=length(pixel)*.72;
    dirt*=1.+pebble(skew,span*5.)*(.20-.41*paint_seed(floor(skew)*.32));
    dirt*=1.0+(.19*pebble(p*7.,span*7.)-.32*pebble(p*10.,span*10.))*(1.-smoothstep(.035,.093,span));
    return dirt;
}
vec3 boards(vec2 p, int st, vec2 pixel){
    vec2 oak=p;
    p.x*=.83;p.y*=3.;
    vec2 footprint=pixel*vec2(.83,3.);
    p.x+=mod(floor(p.y),3.)*.325;
    float id=paint_seed(floor(p));
    vec2 uv=fract(p)-.5;
    float b=bevel(uv,vec2(.5),.036);
    // Keep a hairline of shadow between planks. Cap the coverage so it
    // loses contrast as the join becomes narrower than a pixel.
    float aa=max(.006,.5*(abs(uv.x)>abs(uv.y)?footprint.x:footprint.y));
    float edge=clamp((b+.005+aa)/(2.*aa),0.,min(1.,.005/aa));
    vec3 base=vec3(.57,.291,.116);
    if(st==0){base=vec3(.728,.454,.213);}
    if(st==1){base=vec3(.376,.177,.101);}
    if(st==4){base=vec3(.351,.51,.51);}
    if(st==5){base=vec3(.785,.71,.564);}
    base*=mix(vec3(1.),stained_wood(oak),ground_grain()*2.)*(.707+.277*id);
    float lip=smoothstep(-.015-aa,-.015+aa,b)*min(1.,.015/aa);
    return base*(1.-.38*edge+.08*lip*(1.-edge));
}
vec3 cobble(vec2 p,int st,vec2 pixel){
    vec2 stretch=st==2?vec2(2.12,3.8):vec2(2.23,2.5);
    p*=stretch;
    p.x+=.5*mod(floor(p.y),2.);
    vec2 tile=floor(p);
    float id=paint_seed(tile);
    vec2 uv=fract(p)-.5;
    float r=st==2?.059:.14;
    float corner=bevel(uv,vec2(.477),r)+.024*(paint_noise(p*8.)-.5);
    vec2 footprint=pixel*stretch;
    float aa=max(.0125,.5*(abs(uv.x)>abs(uv.y)?footprint.x:footprint.y));
    float inner=1.-smoothstep(-.0065-aa,-.0065+aa,corner);
    vec3 base=mix(vec3(.44,.36,.274),vec3(.875,.724,.523),id);
    if(st==2){base=mix(vec3(.484,.151,.071),vec3(.804,.392,.189),id);}
    if(st==3){base=mix(vec3(.184,.214,.241),vec3(.44,.463,.42),id);}
    if(st==5){base=mix(vec3(.493,.598,.619),vec3(.823,.851,.813),id);}
    base*=1.+(.11*paint_noise(p*6.)-.042) + smoothstep(-.051,-.024,corner)*(.08-.41*uv.y);
    return mix(st==3?vec3(.106,.093,.068):vec3(.386,.279,.167),base,inner);
}
vec3 ceramic(vec2 p,int st,vec2 pixel){
    p*=2.;
    float check=mod(floor(p.x)+floor(p.y),2.);
    vec3 cream=vec3(.809,.674,.457);
    vec3 glaze=st==3?vec3(.654,.245,.242):vec3(.064,.253,.247);
    vec2 v=fract(p)-.5;
    vec2 aa=max(vec2(.011),pixel);
    vec2 joint=clamp((abs(v)-.5+aa)/(2.*aa),vec2(0.),vec2(.5));
    check=mix(check,1.-check,joint.x+joint.y-2.*joint.x*joint.y);
    float half_pixel=abs(v.x)>abs(v.y)?aa.x:aa.y;
    float rim=clamp((bevel(v,vec2(.492),.042)+.007+half_pixel)/(2.*half_pixel),0.,min(1.,.015/half_pixel));
    vec3 tile=mix(cream,glaze,check);
    float width=max(.018,pixel.x+pixel.y);
    float medallion=1.-smoothstep(.51-width,.51+width,abs(v.x)+abs(v.y));
    tile*=.9+.1*medallion+.056*paint_seed(floor(p));
    return tile*(1.-.35*rim);
}
void vertex(){
    // The lunar grid moves with the globe. Keep the grain on the tiles.
    world_pos=VERTEX.xz;
    pattern=ivec4(round(COLOR*255.));
}
void fragment(){
    vec2 p=world_pos;
    // Derive the footprint before staggering tiles or cutting away the path.
    vec2 pixel=fwidth(p);
    vec2 q=UV-.5;
    int st=pattern.y;
    bool road=pattern.x==1;
    vec3 col;
    if(road){
        bool left=(pattern.z & (q.x<0.?1:2))!=0;
        bool far_side=(pattern.z & (q.y<0.?4:8))!=0;
        vec2 edge=vec2(left?.84:.427,far_side?.84:.427);
        float d=bevel(q,edge,.277);
        float grain=paint_noise(p*15.)*.025+paint_noise(p*4.)*.062;
        if(st==0){d+=grain-.041;}
        if(d>0.)discard;
        if(st==0)col=honey(p,pixel);
        else if(st==4)col=boards(p,5,pixel);
        else col=cobble(p,st,pixel);
        col*=1.-(st==0?.36:.22)*smoothstep(st==0?-.19:-.077,.0,d);
    }else{
        if(st==2||st==3)col=ceramic(p,st,pixel)*brush_tint(texture(strokes,p*.28));
        else col=boards(p,st,pixel);
        if(room_extent.x>0.){
            vec2 wall=room_extent-abs(p);
            float light=smoothstep(.0,1.65,min(wall.x,wall.y));
            col*=mix(vec3(.54,.62,.81),vec3(1.),light);
        }
    }
    col=weather_surface(col,p,0.);
    ALBEDO=col;
    bool wood=road ? st==4 : st!=2 && st!=3;
    ROUGHNESS=wood?.64:(road?.86:.44);
    SPECULAR=wood?.31:(road?.2:.42);
    vec2 marks=ground_marks(p*(wood?vec2(.48,1.64):vec2(1.)));
    FINISH_GROUND(p,marks.x,marks.y,road?.87:.54);
    EMISSION=ALBEDO*.046*(1.-evening*.69);
}
