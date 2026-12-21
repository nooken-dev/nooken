shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

// One panorama per facade. Draw only what the windows reveal, so an orbit
// outside the building can never put a tower in front of the player.
uniform float evening = 0.;
uniform int weather = 0;
uniform bool upstairs = false;
varying vec2 pane;
varying vec2 parallax;

void vertex() {
    vec3 right = normalize(MODEL_MATRIX[0].xyz);
    vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
    vec3 view = normalize(p - CAMERA_POSITION_WORLD);
    pane = vec2(dot(p, right) * .46 + right.z * 9., 1. - UV.y);
    parallax = vec2(dot(view,right) * .32, view.y * .21 + (upstairs ? .037 : .085));
}

float seed(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1137,.0973,.1031));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

// Roofs, stepped setbacks, windows, a shaded side and a few radio masts.
// Nearest buildings move more slowly across the pane than the far shore.
vec3 towers(vec2 p, vec3 scene, float layer, float dark) {
    float block = floor(p.x);
    float id = seed(vec2(block, layer));
    float face = fract(p.x) - .5;
    float span = .24 + .21 * fract(4.37 * id);
    float h = .24 + .59 * id;
    float step_up = p.y - h;
    if (step_up > .0 && abs(face) < .034 && step_up < .115 && id > .72) {
        return step_up > .097 ? vec3(1.,.273,.15) : mix(vec3(.171,.337,.451),vec3(.072,.132,.199),dark);
    }
    float setback = step_up > -.08 ? .12 * step(.57,id) : 0.;
    float w = span - setback;
    if (abs(face) > w || step_up > .0) {
        return scene;
    }
    vec3 wall = mix(vec3(.166,.39,.502), vec3(.656,.785,.799), fract(id * 61.));
    if (id < .29) {
        wall = vec3(.823,.53,.342);
    }
    wall = mix(wall, vec3(.019,.062,.151) * (1.3 - .71 * id), dark);
    float flank = face > .39 * w ? .67 : 1.;
    vec2 cell = vec2((face + 1.) * 9., step_up * 14.);
    vec2 frame = abs(fract(cell) - .5);
    float glass = 1. - smoothstep(.25,.4,max(frame.x,frame.y));
    vec3 tint = mix(vec3(.183,.404,.58), vec3(.137,.24,.417), dark);
    float occupied = step(.53, seed(floor(cell) + block * 41.));
    tint = mix(tint, vec3(1.72,.935,.321), dark * occupied);
    vec3 facade = mix(wall, tint, glass * .91);
    if (step_up > -.021 || abs(face) > w - .023) {
        facade = wall * 1.28;
    }
    return facade * flank;
}

void fragment() {
    float sunset = sin(PI * evening);
    float dark = evening * evening;
    vec2 p = pane + parallax;
    vec3 sky = mix(vec3(.898,.937,.912),vec3(.065,.499,.98),smoothstep(.22,1.02,p.y));
    sky = mix(sky,vec3(1.17,.525,.23),sunset * (1. - smoothstep(.23,.93,p.y)));
    sky = mix(sky,vec3(.018,.042,.153),dark);
    float sun = length(vec2(mod(p.x + 5.7, 12.) - 6., p.y - .81 + .23 * sunset));
    sky += vec3(1.,.86,.536) * (.84 - .48 * dark) * (1. - smoothstep(.10,.109,sun));
    float drift = p.x + TIME * .012;
    vec2 wisp = vec2(mod(drift,2.) - 1., p.y - .68 - .11 * sin(drift * 1.57));
    float crown = min(length(wisp * vec2(.54, 1.)) - .128,
                      length((wisp + vec2(.229,.041)) * vec2(.49,1.)) - .093);
    crown = min(crown, length((wisp - vec2(.237,-.046)) * vec2(.5,1.)) - .081);
    float cloud = smoothstep(-.08,-.063,wisp.y) * (1. - smoothstep(-.015,.012,crown));
    sky = mix(sky,vec3(1.11,1.054,.951),.79 * cloud * (1. - dark));
    vec2 star = p * 29.;
    float speck = step(.967,seed(floor(star))) * (1. - smoothstep(.02,.16,length(fract(star) - .5)));
    sky += vec3(.75,.83,1.) * speck * dark;
    float far_hills = .349 + .084 * sin(p.x * 1.68) + .052 * cos(p.x * 3.1);
    vec3 horizon = mix(sky,vec3(.082,.364,.429) * (1. - dark * .83),.53);
    vec3 scene = p.y < far_hills ? horizon : sky;
    vec3 far_city = towers(p * vec2(3.4,1.54),scene,1.,dark);
    scene = mix(scene,far_city,.65);
    if (p.y < .187) {
        float sunpath = sin(p.y * 328. - TIME + sin(17. * p.x + TIME));
        scene = mix(vec3(.105,.513,.664),vec3(.028,.101,.182),dark);
        scene += vec3(.14,.157,.188) * smoothstep(.75,.99,sunpath);
    }
    vec2 near = pane + .42 * parallax;
    vec3 city = towers(near * vec2(1.7,1.17) + vec2(.375,.137),scene,2.,dark);
    scene = mix(scene, city, .92);
    if (weather != 0) {
        bool snow = weather == 2;
        float grey = dot(scene,vec3(.25,.64,.11));
        scene = mix(scene,vec3(grey),.31) * (snow ? 1.04 : .63);
        vec2 streak = pane * vec2(21.,13.);
        streak.y += TIME * (snow ? 1.2 : 10.);
        streak.x += snow ? .38 * sin(TIME + pane.y * 5.) : .163 * streak.y;
        float h = seed(floor(streak));
        vec2 drop = fract(streak) - .5 + (vec2(h,fract(32. * h)) - .5) * .62;
        float d = length(drop / (snow ? vec2(.069) : vec2(.028,.21)));
        scene += vec3(.543,.693,.856) * (1. - smoothstep(.5,1.2,d)) * h;
    }
    float ray = fract(.85 * pane.x - .37 * pane.y + .29 * parallax.x);
    float glint = smoothstep(.10,.13,ray) - smoothstep(.20,.24,ray);
    scene += vec3(.55,.831,1.) * (.025 + .065 * glint);
    if (OUTPUT_IS_SRGB) {
        scene = pow(scene, vec3(1. / 2.2));
    }
    ALBEDO = scene;
}
