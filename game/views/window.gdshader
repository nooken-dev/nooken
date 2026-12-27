shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;
#include "res://assets/shaders/brushwork.gdshaderinc"

// Two continuous panoramas. The three rows are midday, golden hour and night.
uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D hedge : source_color, filter_linear_mipmap, repeat_disable;
uniform float evening : hint_range(0.,1.) = 0.;
uniform int weather = 0;
uniform int season = 0;
// Camera-independent direction, center and hedge crop for this sash.
instance uniform vec3 outlook = vec3(0., .412, .5);
varying vec2 pane;
varying vec2 frame_shift;

void vertex() {
    // The original GLB uses UV as Glaze selectors. Use true local metres
    // instead, so the fanlight and the rectangles show one continuous view.
    pane = vec2(VERTEX.x/1.333 + .5, (2.381 - VERTEX.y)/1.468);
    vec3 pivot = (MODEL_MATRIX * vec4(0.,1.647,0.,1.)).xyz;
    vec3 aim = normalize(pivot - CAMERA_POSITION_WORLD);
    frame_shift = vec2(dot(aim, normalize(MODEL_MATRIX[0].xyz)), -aim.y-.31);
}

float seed(vec2 p) {
    vec3 q = fract(p.xyx*vec3(.1031,.1172,.0973));
    q += dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}

// World outside the sash. One angled streak or flake per moving cell.
float fall(vec2 uv, bool snow, float time, float size) {
    vec2 pos = uv * vec2(10.,snow ? 9. : 6.)*size;
    pos.x += snow ? .26*sin(time*1.3 + uv.y*3.) : .175*pos.y;
    pos.y -= time*(snow ? 1.3 : 11.)*size;
    vec2 cell = floor(pos);
    float h = seed(cell);
    vec2 ray = fract(pos) - .5 + (vec2(h,fract(29.*h))-.5)*.75;
    vec2 r = snow ? vec2(.045,.038) : vec2(.020,.181);
    float d = length(ray/r);
    float softness = clamp(.5*fwidth(d),.24,1.);
    return (1.-smoothstep(1.-softness,1.+softness,d))*smoothstep(.24,.95,h);
}

void fragment() {
    bool town = outlook.x > .5;
    bool snow = weather == 2;
    float wet = weather == 0 ? 0. : 1.;
    float light = 1.-evening;
    float phase = TIME + outlook.z*9.;
    vec2 uv = (pane-.5)*vec2(.391,.861)+vec2(outlook.y,.495);
    uv += frame_shift*vec2(.072,.128);
    // Cloud movement and ripples far below the skyline. Keep the architecture rigid.
    float crest = 1.-smoothstep(.068,.164,uv.y);
    uv.x += crest * .015 * sin(TIME*.095 + outlook.x);
    float water = town ? 0. : smoothstep(.755,.80,uv.y)*(1.-smoothstep(.856,.905,uv.y));
    uv.x += water*.004*sin(uv.y*183. + TIME*1.61);
    vec2 coords = vec2((clamp(uv.x,.008,.992)+outlook.x)*.5,
                       (clamp(uv.y,.008,.992)+step(.52,evening))/3.);
    float turn = evening < .52 ? evening/.52 : (evening-.52)/.48;
    vec3 landscape = mix(texture(panorama,coords).rgb,texture(panorama,coords+vec2(0.,1./3.)).rgb,turn);
    // Restore a little light and atmosphere through the glazing. The warm
    // yellow rectangles in the night bake remain distinct from the cool sea.
    float warm = smoothstep(.35,.73,landscape.r);
    float glitter = sin(172.*uv.y+sin(uv.x*43.+TIME*1.5)*2.7+TIME*2.3);
    landscape += water*smoothstep(.82,.991,glitter)*(.12+.18*light)*vec3(.54,.85,1.);
    vec4 wash = texture(strokes,uv*vec2(1.27,.87));
    landscape *= brush_tint(wash)*(vec3(1.04,1.065,1.06) + warm*evening*1.9);
    vec3 mist = mix(vec3(.05,.081,.14),vec3(.466,.759,.963),light);
    landscape = mix(landscape,mist,.043+.056*light);
    // Light through salt haze at sundown, strongest in the sky and
    // reflected water. Retain the evening blue further from the horizon.
    float sunset = sin(evening*3.14159265);
    sunset *= sunset*(1.-.78*wet);
    float sky = (1.-smoothstep(.18,.47,uv.y))*smoothstep(.38,.70,landscape.b);
    landscape *= 1.+sunset*vec3(.175,-.039,-.168);
    landscape = mix(landscape,vec3(1.12,.46,.225),sunset*(.056+.36*sky+.14*water));
    if (!town && season == 0) {
        float chute = 1.-smoothstep(.032,.045,abs(uv.x-.574));
        chute *= smoothstep(.47,.53,uv.y)*(1.-smoothstep(.713,.759,uv.y));
        float foam = sin(uv.y*80.-TIME*5.7 + sin(uv.x*218.)*6.);
        landscape += chute*max(foam,0.)*vec3(.083,.13,.167)*(.42+.58*light);
    }
    if (weather != 0) {
        float keep = 1.-warm*.8*evening;
        float grey = dot(landscape,vec3(.27,.6,.13));
        vec3 cloud = mix(landscape,vec3(grey),.31);
        cloud *= snow ? vec3(.89,1.,1.05) : vec3(.56,.68,.80);
        landscape = mix(landscape,mix(cloud,mist,snow ? .35 : .145),keep);
    }

    // A closer hedge has more parallax than the buildings. Leaves move a
    // few millimetres in the breeze, staying outside the room at all times.
    vec2 leaf = vec2((pane.x-.5)*.487 + outlook.z, (pane.y-.70)/.346);
    leaf += frame_shift*vec2(.146,.384);
    leaf.x += .004*sin(phase*1.36+leaf.x*11.) + .003*cos(TIME*2.11+leaf.x*29.);
    vec4 green = texture(hedge,leaf);
    green.a *= smoothstep(.0,.066,leaf.y);
    float glints = texture(strokes,leaf*vec2(.98,.59)).b;
    vec3 plant = green.rgb*mix(vec3(.65,.78,.99),vec3(1.34,1.22,.81),glints);
    if (season == 3) {
        plant = mix(plant,plant.ggr*vec3(1.27,.51,.19),.85);
    }
    if (snow) {
        plant = mix(plant,vec3(.9,.975,1.),smoothstep(.31,.59,plant.g)*.946);
    }
    plant *= mix(vec3(.047,.095,.222),vec3(1.),light);
    plant *= (1.-wet*.28)*(1.+sunset*vec3(.21,-.08,-.23));
    vec3 scene = mix(landscape,plant,green.a*.944);
    if (weather != 0) {
        vec2 p = pane + vec2(outlook.z*2.,0.);
        float flakes = fall(p,snow,phase,1.)+.64*fall(p+.375,snow,phase*.717,1.62);
        scene += vec3(.82,.94,1.)*flakes*(.11+.46*light)*(snow ? 1.53 : .73);
    }
    float diagonal = fract(pane.x+.34*pane.y+.21*frame_shift.x);
    float gleam = smoothstep(.21,.31,diagonal)*(1.-smoothstep(.37,.39,diagonal));
    float border = smoothstep(.363,.54,abs(pane.x-.5));
    scene += vec3(.65,.87,1.)*(.39+.61*light)*(.009+.031*gleam+.018*border);
    ALBEDO = scene;
}
