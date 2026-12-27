shader_type spatial;
render_mode unshaded, fog_disabled;
#include "res://plugins/host/location/waterfront/atmosphere.gdshaderinc"
#include "res://plugins/host/location/waterfront/glazing.gdshaderinc"
#include "res://assets/shaders/brushwork.gdshaderinc"
uniform bool still = false;

// World-space facade details. Window grids follow the two actual faces of
// each building and the same windows stay occupied on both storeys.
varying vec3 city;
varying vec3 wall;
varying vec2 grid;
varying vec2 bounds;
varying vec3 paint;

void vertex() {
    city = VERTEX;
    wall = NORMAL;
    bounds = round(COLOR.zw*255.);
    grid = COLOR.xy*bounds;
    // Choose the masonry at the vertices, once per facade.
    int kind = int(UV.x);
    paint = vec3(.64,.679,.68);
    if (kind==1) paint=vec3(.91,.69,.387);
    if (kind==2) paint=vec3(.059,.18,.218);
    if (kind==3) paint=vec3(.68,.196,.086);
    if (kind==4) paint=vec3(.69,.842,.812);
    if (kind==5) paint=vec3(.947,.414,.162);
    if (kind==6) paint=vec3(.13,.294,.52);
    if (kind==7) paint=vec3(.162,.535,.45);
    if (kind==9) paint=vec3(.076,.127,.15);
    if (kind==10) paint=vec3(.088,.158,.194);
    if (kind==11) paint=mix(vec3(.018,.206,.079),vec3(.297,.6,.069),smoothstep(-.39,.84,wall.y));
    if (kind==13) paint=vec3(.927,.115,.046);
    if (kind==15) paint=vec3(.293,.425,.492);
    if (kind==16) paint=vec3(.042,.261,.51);
    if (kind==17) paint=vec3(.36,.166,.09);
    if (kind==19) paint=vec3(.134,.383,.218);
    if (kind==20) paint=vec3(.027,.321,.293);
    if (kind==21) paint=vec3(.79,.142,.047);
    if (kind==22) paint=vec3(.982,.823,.549);
}

vec3 facade(float family, float id, out vec3 emission) {
    vec2 pos=fract(grid);
    vec2 edge=abs(pos-.5);
    vec2 aa=min(fwidth(grid)*.53,vec2(.21))+.004;
    bool tower=family==2. || family==6.;
    vec2 size=tower ? vec2(.465,.413) : vec2(.314,.319);
    if (family==4.) size=vec2(.215,.38);
    if (family==3.) edge.y+=smoothstep(.61,.86,pos.y)*edge.x*edge.x*1.17;
    vec2 pane=1.-smoothstep(size-aa,size+aa,edge);
    float mask=pane.x*pane.y;
    float seed=hash_cell(floor(grid)+vec2(id,id*.21));
    float trim=smoothstep(.442-aa.y,.442+aa.y,edge.y);
    float lintel=smoothstep(.71,.97,pos.y);
    float corner=1.-smoothstep(.06,.23,min(grid.x,bounds.x-grid.x));
    vec3 stone=paint*(.83-.34*lintel+.28*trim+.32*corner);
    vec3 glazing=mix(vec3(.009,.048,.092),vec3(.126,.451,.641),
        clamp(.13+.67*grid.y/bounds.y+.091*sin(grid.x*.73+id)+seed*.12,0.,1.));
    // A reflected streak crosses a bank of windows. Individual panes have
    // deep reveals, lowered shades and different lights after sunset.
    float band=abs(fract((grid.x+grid.y*.61)*.153+id*.225)-.5);
    glazing+=vec3(.104,.18,.221)*(1.-smoothstep(.07,.17,band));
    float recess=smoothstep(.19,.37,pos.x)*(1.-smoothstep(.64,.88,pos.y));
    float blind=smoothstep(.7,.731,seed)*smoothstep(.3+.31*seed,.344+.31*seed,pos.y);
    float divider=1.-smoothstep(.006,.044+aa.x,edge.x);
    glazing=mix(glazing*(.53+.73*recess),vec3(.634,.658,.623),blind*.77);
    glazing*=1.-divider*(tower ? .16 : .56);
    vec3 lamp=mix(vec3(2.24,1.126,.324),vec3(.462,1.21,1.84),step(.84,seed));
    float occupied=smoothstep(.415,.56,seed)*smoothstep(.21,.86,evening);
    emission=lamp*(occupied*mask*(.27+.86*fract(seed*174.))*(1.-.71*blind-.21*divider));
    return mix(stone,glazing,mask);
}

vec3 harbour(vec3 view, float night) {
    float t = still ? 0. : TIME;
    vec4 swells = texture(strokes,city.xz*vec2(.033,.061)+t*vec2(.004,-.008));
    vec4 ripple = texture(strokes,city.xz*vec2(.057,.17)+t*vec2(-.014,.037)+swells.ra*.036);
    float glitter = smoothstep(.76,.94,ripple.g)*smoothstep(.29,.78,swells.a);
    float path = dot(normalize(view.xz+vec2(.001)),normalize(sun_dir.xz));
    vec3 water = mix(vec3(.008,.162,.354),vec3(.039,.49,.448),swells.r);
    water = mix(water,vec3(.012,.041,.115),night)*(.76+.29*ripple.a+.21*ripple.g);
    water += vec3(.35,.795,.844)*glitter*(.6-.43*night);
    if (weather==0) {
        water += sunlight*pow(max(.0,path),42.)*(.067+glitter*.99);
    }
    return water;
}

void fragment() {
    vec3 world = (MODEL_MATRIX * vec4(city,1.)).xyz;
    vec3 ray=normalize(world-CAMERA_POSITION_WORLD);
    float range=length(world-CAMERA_POSITION_WORLD);
    if (!through_glass(CAMERA_POSITION_WORLD,ray,range)) discard;
    float kind=floor(UV.x);
    float night=smoothstep(.3,.99,evening);
    float up=smoothstep(.34,.89,wall.y);
    float light=max(.0,dot(wall,sun_dir));
    vec3 color=paint;
    vec3 emission=vec3(0.);
    if (kind<8.) {
        color=facade(kind,floor(UV.y),emission);
        vec2 face=vec2(city.x+city.z,city.y);
        color*=brush_tint(texture(strokes,face*vec2(.039,.061)));
    } else if (kind==11.) {
        vec4 leaves=texture(strokes,(city.xy+city.z*vec2(.77,-.62))*.192);
        color*=mix(vec3(.52,.73,1.11),vec3(1.46,1.22,.88),leaves.b);
    } else if (kind==9.) {
        vec2 line=abs(abs(city.xz)-vec2(23.2,20.3));
        float dash=step(.42,fract((city.x+city.z)*.31));
        color+=vec3(.61,.53,.35)*dash*(1.-smoothstep(.03,.09,min(line.x,line.y)));
    }
    if (weather==2) color=mix(color,vec3(.956,.979,1.),up*(kind==9. ? .43 : .97));
    if (weather==1) color*=.72+.083*up;
    // Warm bounce from the waterfront and cooler shade on the narrow
    // streets. Keep some side light even on the sunward stretch of coast.
    vec3 bounce=vec3(.321,.418,.621)+wall.x*.114+wall.y*.126+wall.z*.067;
    vec3 diffuse=bounce+sunlight*light*(weather==0 ? 1. : .22);
    diffuse=mix(diffuse,vec3(.058,.085,.179),night);
    color*=diffuse*mix(.43,1.,smoothstep(-26.,-4.,city.y));
    color+=emission;
    if (kind==12.) color=vec3(2.2,.121,.03)*(.75+.23*sin(TIME*3.+city.x));
    if (kind==18.) color=mix(vec3(1.,.646,.164),vec3(2.3,1.21,.261),night);
    if (kind==14.) color=harbour(ray,night);
    float fog=smoothstep(visibility.x,visibility.y,range)*haze;
    fog*=weather==0 ? .24-.078*night : .52;
    color=mix(color,horizon(ray),fog);
    ALBEDO=OUTPUT_IS_SRGB ? pow(max(color,vec3(.0)),vec3(.45455)) : color;
}
