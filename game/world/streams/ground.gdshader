shader_type spatial;
#include "res://assets/shaders/scenery_lighting.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://world/weather/surface.gdshaderinc"
#define PAINTED_GARDEN
#include "res://assets/shaders/ground_detail.gdshaderinc"
uniform sampler2D garden_map : filter_nearest, repeat_disable;
uniform vec2 origin;
uniform float evening = 0.;
uniform bool wading = false;
uniform float current_speed = 1.;
uniform vec4 wakes[4];
varying vec2 ground;

void vertex() {
    ground=VERTEX.xz+origin;
}

// Four neighbouring paint cells surround a point. The smooth diagonal saddle
// joins diagonal strokes while still rounding both banks of a one-tile bend.
float field(vec4 cells,vec4 weights,vec2 f) {
    float level=dot(cells,weights);
    float pair=step(.99,cells.x*cells.w+cells.y*cells.z)*(1.-step(2.5,dot(cells,vec4(1.))));
    return level+pair*5.32*f.x*f.y*(1.-f.x)*(1.-f.y);
}

vec3 palette(vec2 tile) {
    if (tile.x>.5) {
        if (tile.y<1.5) return vec3(.014,.278,.355);
        if (tile.y<2.5) return vec3(.026,.389,.549);
        return vec3(.011,.224,.163);
    }
    if (tile.y<1.5) return vec3(.216,.341,.038);
    if (tile.y<2.5) return vec3(.037,.263,.068);
    if (tile.y<3.5) return vec3(.089,.286,.073);
    if (tile.y<4.5) return vec3(.169,.293,.047);
    if (tile.y<5.5) return vec3(.094,.219,.054);
    return vec3(.064,.249,.141);
}

float ellipse(vec2 v,vec2 scale,float blur) {
    return 1.-smoothstep(1.-blur,1.+blur,length(v/scale));
}

// The clover, gravel and flecks use world coordinates so a changed neighbour
// only reshapes the bank. The seed pattern stays fixed as the player paints.
vec3 carpet(vec2 p,vec3 base,float cover,float grain,float fade) {
    float broad=wx_cloud(p*2.61);
    vec3 lawn=base*(.79+.37*broad+.193*grain-.073*wx_cloud(p*31.));
    vec2 plot=mat2(vec2(.94,.34),vec2(-.34,.94))*p*5.43;
    float k=wx_seed(floor(plot));
    vec2 v=fract(plot)-.5+.32*(fract(k*vec2(23.19,8.41))-.5);
    vec2 dir=normalize(fract(k*vec2(67.14,49.77))-.501);
    vec2 sprig=mat2(dir,vec2(-dir.y,dir.x))*v;
    float leaves=ellipse(vec2(abs(sprig.x)-.094,sprig.y-.071),vec2(.081,.121),.193);
    leaves=max(leaves,ellipse(sprig+vec2(.0,.121),vec2(.115,.09),.216));
    lawn*=1.+leaves*fade*(fract(31.412*k)-.47)*.733;
    lawn*=.78+.22*smoothstep(.44,.691,cover);
    lawn=mix(lawn,lawn*vec3(1.63,1.23,.77),smoothstep(.61,.917,broad)*.641);
    return weather_surface(lawn,p,1.);
}

float pulse(vec2 p,vec4 hit,float blur) {
    float age=hit.z;
    float r=length(p-hit.xy);
    float d=r-.041-.437*sqrt(clamp(age,.0,1.));
    float first=1.-smoothstep(.003,.013+blur,abs(d));
    float echo=(1.-smoothstep(.0,.011+blur,abs(d+.081)))*.54;
    return (first+echo)*hit.w*(1.-smoothstep(.123,.944,age));
}

float current(vec2 p,vec2 flow,float t) {
    // Two overlapping advections prevent streaks stretching indefinitely at
    // a bend. They travel through a complete loop without a phase jump.
    float step_a=fract(t*.349);
    float step_b=fract(t*.349+.5);
    vec2 axis=vec2(5.3,8.73);
    float a=wx_cloud((p-flow*(step_a-.5)*.83)*axis);
    float b=wx_cloud((p-flow*(step_b-.5)*.83)*axis);
    return mix(a,b,abs(step_a*2.-1.));
}

float twinkle(vec2 p,float t) {
    vec2 square=p*vec2(1.519,2.81);
    float id=wx_seed(floor(square));
    vec2 s=abs(fract(square)-.5+.58*(fract(id*vec2(35.,137.))-.5));
    float beat=smoothstep(.749,.993,sin(t*1.94+id*163.));
    return beat*step(.56,id)*(1.-smoothstep(.132,.432,s.x*s.y*114.+length(s)*3.42));
}

float crossing(vec2 p,float style) {
    vec2 q=abs(fract(p)-.5);
    if (style>4.5) return (style>5.5?q.x:q.y)-.403;
    float outer=min(length(q-vec2(.337,.0)),length(q-vec2(.0,.337)))-.132;
    return min(length(q)-.184,outer);
}

vec3 creek(vec2 p,vec3 dye,float level,vec2 flow,float grain,float fade,float pixel,float style) {
    float t=TIME*current_speed;
    float ripple=current(p,flow,t);
    float under=wx_cloud(p*2.645+vec2(.066*t,-.027*t));
    float shelf=wx_cloud(p*.979+5.3);
    float depth=smoothstep(.565,.987,level*.889+.111*shelf+.082*(under-.5));
    vec3 stream=mix(vec3(.126,.513,.414),dye,depth);
    stream*=.701+.206*under+.133*ripple+.374*shelf;
    // A few gravel bars break the shallows. Deeper water obscures them.
    vec2 plot=mat2(vec2(4.7,1.53),vec2(-1.53,4.7))*p+.059*vec2(ripple,under);
    float k=wx_seed(floor(plot));
    vec2 v=fract(plot)-.5+.496*(fract(k*vec2(15.9,4.47))-.5);
    vec2 size=vec2(.068+.153*fract(k*18.157),.119+.078*fract(k*31.19));
    float rock=ellipse(v,size,.216)*step(.556,k)*fade;
    float pebble=rock*(1.-.92*depth)*smoothstep(.213,.679,under);
    stream=mix(stream,mix(vec3(.109,.247,.237),vec3(.412,.527,.299),k),pebble*.582);
    float shimmer=wx_cloud((p+.053*vec2(under,ripple))*vec2(3.281,14.628)+vec2(.174*t,-.427*t));
    float gloss=smoothstep(.704,.862,.821*shimmer+.179*ripple);
    float streak=smoothstep(.649,.837,ripple)*smoothstep(.49,.692,shimmer);
    stream+=vec3(.112,.156,.151)*gloss+vec3(.123,.267,.258)*streak*fade;
    float wave=level+.036*(ripple-.5)+.009*sin(t*2.624+dot(p,vec2(9.64,6.34)));
    float foam=1.-smoothstep(.609,.644+pixel,wave);
    float lace=(1.-smoothstep(.002,.013+pixel,abs(wave-.681)))*smoothstep(.397,.723,ripple);
    stream*=.769+.231*smoothstep(.605,.772,wave);
    stream=mix(stream,vec3(.692,.911,.817),max(foam*.854,lace*.679)*(.494+.478*ripple));
    vec3 soil=mix(vec3(.18,.122,.048),vec3(.53,.371,.177),.84*grain+.16*k);
    soil=mix(soil,vec3(.671,.561,.413)*(.72+.41*k),rock*.66);
    soil*=.69+.353*smoothstep(.511,.564,level);
    vec3 bank=weather_surface(soil,p,.19);
    float access=smoothstep(.591-pixel*.43,.603+pixel*.43,level);
    vec3 water=stream*(1.-.117*precipitation.x);
    if (style>3.5) {
        float d=crossing(p,style);
        float border=smoothstep(-.007,.069,d);
        float edge=d-.018-.011*ripple;
        float wash=(1.-smoothstep(.003,.012+pixel,abs(edge)))*smoothstep(.365,.632,shimmer);
        water*=.472+.528*border;
        water=mix(water,vec3(.714,.904,.859),.619*wash);
        bank*=.573+.427*border;
    }
    if (wading) {
        float rings=.0;
        for (int i=0;i<4;i++) rings+=pulse(p,wakes[i],pixel*.42);
        water+=vec3(.54,.793,.812)*rings;
    }
    return mix(bank,water,access);
}

void fragment() {
    vec2 p=ground;
    vec2 u=p-.5;
    ivec2 corner=ivec2(floor(u))+ivec2(21,17);
    vec4 a=round(texelFetch(garden_map,corner,0)*255.);
    vec4 b=round(texelFetch(garden_map,corner+ivec2(1,0),0)*255.);
    vec4 c=round(texelFetch(garden_map,corner+ivec2(0,1),0)*255.);
    vec4 d=round(texelFetch(garden_map,corner+ivec2(1,1),0)*255.);
    float pixel=clamp(length(fwidth(p))*.553,.002,.036);
    if (a.y+b.y+c.y+d.y<.5) discard;
    vec2 f=fract(u);
    f=mix(f,f*f*(3.-2.*f),.63);
    vec4 weights=vec4((1.-f.x)*(1.-f.y),f.x*(1.-f.y),(1.-f.x)*f.y,f.x*f.y);
    vec4 rivers=step(vec4(.5),vec4(a.x,b.x,c.x,d.x));
    vec4 gardens=step(vec4(.5),vec4(a.y,b.y,c.y,d.y))-rivers;
    float grain=wx_cloud(p*11.873);
    float undulation=(wx_cloud(p*3.446)-.5)*.108+(grain-.5)*.042;
    float wet=field(rivers,weights,f)+undulation;
    float bed=field(gardens,weights,f)+undulation*1.32;
    if (wet<.487 && bed<.449) discard;
    bool water=wet>.487;
    vec4 blend=weights*(water?rivers:gardens);
    blend/=max(.001,dot(blend,vec4(1.)));
    vec3 base=palette(a.rg)*blend.x+palette(b.rg)*blend.y+palette(c.rg)*blend.z+palette(d.rg)*blend.w;
    float fade=1.-smoothstep(.009,.033,pixel);
    vec3 shade;
    if (water) {
        vec2 flow=(a.ba*blend.x+b.ba*blend.y+c.ba*blend.z+d.ba*blend.w-128.)/127.;
        float style=f.y<.5?(f.x<.5?a.r:b.r):(f.x<.5?c.r:d.r);
        shade=creek(p,base,wet,flow,grain,fade,pixel,style);
    } else {
        shade=carpet(p,base,bed,grain,fade);
    }
    float gloss=smoothstep(.585,.693,wet);
    ALBEDO=shade;
    ROUGHNESS=mix(.943,.357,gloss);
    SPECULAR=mix(.094,.193,gloss);
    vec2 soil=p*nooken_ground_scale;
    float ridges=0.;
    float speck=0.;
    if (nooken_ground_detail>0.) {
        if (nooken_normal_mapping!=0.) ridges=wx_cloud(soil*(15.3*nooken_normal_scale));
        if (nooken_procedural_noise!=0.) speck=wx_cloud(soil*(11.2*nooken_noise_scale))-.5;
    }
    FINISH_GROUND(p,ridges*(1.-gloss)*fade,speck*fade*(1.-gloss),1.-gloss);
    EMISSION=ALBEDO*mix(.074,.139,gloss)*(1.-.726*evening);
    if (gloss>.5) {
        float crown=twinkle(p,TIME)*(1.-precipitation.x*.887)*(1.-evening*.812);
        EMISSION+=vec3(.936,.977,.991)*crown*1.529;
    }
}

