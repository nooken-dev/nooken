shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled, shadows_disabled;

// The resolved opaque scene is shared with the main camera. Never take a
// CPU capture or render another island for the reflection in the glass.
uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest, repeat_disable;
uniform float phase;
uniform float dive;
uniform float strength;
uniform float aperture;
uniform vec2 wavefront; // Travelled distance in metres and remaining energy.

varying float beyond_lip;
varying vec3 view_point;
varying flat vec3 origin;
varying flat vec3 axis;
varying flat vec2 center_uv;

void vertex() {
    // Match displacement exactly at both sides of the UV cut. Leave U
    // unwrapped for interpolation through the last sector of the spiral.
    float a = fract(UV.x) * TAU;
    float s = max(UV.y,0.);
    float turn = 4.7*phase;
    float ripple = .026*sin(3.*a+turn+6.*s) + .016*cos(5.*a-turn*1.63-9.*s);
    VERTEX.xy *= 1.+ripple;
    VERTEX.z += .062*(1.-s)*sin(a*2.-turn*1.4+4.*s);
    // Bending the spine displaces successive rings in depth. The motion
    // carries on when the origin changes from one island to the other.
    VERTEX.xy += s*vec2(.41*cos(3.6*s-turn),.325*sin(4.2*s-turn));
    // Use the same surface for the throat and its surrounding distortion.
    // Only the throat contracts to a point. Its outer rings can still
    // refract the island as the last wave moves away from the closing eye.
    VERTEX *= aperture;
    float outside = max(0.,-UV.y);
    float reach = mix(aperture,3.1,smoothstep(0.,.12,wavefront.y));
    beyond_lip = outside*reach;
    VERTEX.xy += vec2(cos(a),sin(a))*outside*(reach-aperture);
    view_point = (MODELVIEW_MATRIX * vec4(VERTEX,1.)).xyz;
    origin = MODELVIEW_MATRIX[3].xyz;
    axis = normalize(MODELVIEW_MATRIX[2].xyz);
    vec4 clip = PROJECTION_MATRIX * vec4(origin,1.);
    center_uv = .5 + .5*clip.xy/max(.001,clip.w);
}

float ridge(float x, float width) {
    return exp2(-x*x*width);
}

void fragment() {
    float a = UV.x * TAU;
    float wall = max(0.,UV.y);
    float skirt = beyond_lip/max(.12,aperture);
    float v = wall-skirt;
    float radius = aperture+beyond_lip;
    float front = radius-wavefront.x;
    float roll = phase*8.;
    // Measure the travelling wave in world units. Using the shrinking
    // opening's UVs would accelerate the wave as the eye closes.
    float w = front+.021*cos(3.*a+roll+.61*radius)+.012*sin(6.*a-roll);
    float envelope = wavefront.y*ridge(w+.16,6.4)*smoothstep(.0,.21,radius);
    envelope *= (1.-smoothstep(.0,.17,wall))*(1.-smoothstep(1.02,1.25,-UV.y));
    if (skirt>1.21 && envelope<.005) discard;
    // A ray first hits the island, Kitt, or the rolled lip of the throat.
    // Clip the *opening*, not the distant tunnel against the room behind it.
    float sample_z = textureLod(depth_map,SCREEN_UV,0.).r;
    vec4 scene_point = INV_PROJECTION_MATRIX * vec4(0.,0.,mix(CLIP_SPACE_FAR,1.,sample_z),1.);
    float scene_z = -scene_point.z/max(.000001,scene_point.w);
    vec3 ray = view_point/max(.0001,-view_point.z);
    float plane_z = dot(axis,origin)/min(-.04,dot(axis,ray));
    float lip_z = min(-view_point.z,plane_z+.08);
    float visible = mix(smoothstep(-.055,.056,scene_z-lip_z),1.,smoothstep(.8,.99,dive));

    // Shallow waves on the lip turn into long, twisting filaments down
    // the walls. Keep the phase continuous at the UV seam and the transfer.
    float path = a+roll*.66+wall*(2.31+1.6*wall)-skirt*1.75;
    float tide = sin(3.*path-2.*v+roll*.56)+.5*sin(5.*path+11.*v-roll*.42);
    float bend = path+.061*tide+.023*sin(8.*path+roll*.7);
    float wave = .5+.5*cos(5.*bend+v*7.-roll*.82);
    float fine = .5+.5*sin(17.*bend-9.*v+roll*1.3);
    float ripples = .5+.5*sin(31.*bend+14.*v-roll*1.85);
    float lip = v+.033*tide;
    float crest = ridge(lip,82.);
    float edge = ridge(lip+.043,940.);
    float gleam = .5+.5*cos(2.*a-4.*v+roll*.72);
    vec3 ice = vec3(.035,1.18,1.38);
    vec3 sea = vec3(.006,.24,.72);
    vec3 pearl = vec3(1.13,1.81,1.87);

    // Inside the aperture a dark, narrowing well gives the cyan edge
    // contrast. Passing caustics speed up towards the vanishing point.
    float track = wall*(9.+wall*8.)-phase*8.6+.067*tide;
    float pulse = ridge(fract(track+.5)-.5,137.)*(.03+.97*pow(wave,2.));
    float silk = .06*wave+.15*pow(wave,5.)+.14*pow(fine,9.)+.11*pow(ripples,9.);
    float ravels = ridge(fract(bend*(12./TAU)+.5)-.5,128.)*(.4+.6*wave);
    vec3 deep = mix(vec3(.001,.005,.034),vec3(.021,.006,.097),gleam);
    vec3 water = mix(sea,ice,smoothstep(.1,.93,wave));
    vec3 color = deep+water*(silk*.97+ravels*.23+pulse*.48)*(1.-.93*wall);
    color += vec3(.13,.044,.41)*(.16+.58*fine)*wall;
    color += ice*ridge(wall-.158,160.)*(.04+.065*fine);
    float helix = a/TAU+wall*1.64-phase*.73+.014*tide+.024*sin(2.*a+roll+6.*wall);
    float runner = ridge(fract(helix*3.)-.5,380.)*smoothstep(.0,.18,v);
    float wisp = ridge(fract(helix*3.+.076)-.5,620.);
    float corona = .5+.5*sin(a*5.+v*8.-roll*1.68);
    color += (.46*ice+.54*pearl)*(runner+.19*wisp)*(.11+1.14*corona*corona);
    // Specks embedded in successive rings rush past the camera. Stagger
    // them along the helix so they never form a single flat radial fan.
    float lane = a*(47./TAU)+2.17*wall+phase*3.;
    float seed = mod(floor(lane),47.)+.5;
    float scatter = fract(seed*seed*.381966);
    vec2 dot_uv = fract(vec2(lane,wall*13.-phase*(9.+7.*scatter)+scatter*11.))-.5;
    float stars = exp2(-dot(dot_uv*dot_uv,vec2(91.,18.+26.*scatter)));
    color += mix(vec3(2.,.89,.28),pearl,step(.36,gleam))*stars*corona*(.22+.98*scatter);
    // Pigment painted along the folds follows the glass as the waves turn.
    color += COLOR.rgb*(.14+.24*wave);
    color = mix(color,vec3(.001,.006,.035),smoothstep(.48,.9,wall));
    color += (.21*ice+.74*sea)*ridge(wall-.77,682.)*(.25+.91*wave);
    color += pearl*smoothstep(.923,1.,wall)*1.1;
    float alpha = strength;
    if (v<.23) {
        // Pull nearby scenery sideways and stretch it over the glass.
        // The offset goes to zero at the skirt and at the viewport edge.
        vec2 delta = SCREEN_UV-center_uv;
        vec2 cross_axis = vec2(-delta.y,delta.x)*VIEWPORT_SIZE.yx/VIEWPORT_SIZE;
        float gravity = exp(-2.25*skirt)*(1.-smoothstep(.67,1.17,skirt));
        float spin = gravity*(.53+.052*tide+.12*wave);
        float lens = gravity*(.25+.06*tide)-.66*ridge(lip+.015,32.);
        // A crest magnifies the scenery, then a trough squeezes it back.
        // The smaller trailing oscillation disperses behind the front.
        float heave = sin(w*14.)*envelope;
        float refraction = heave*.124/max(.39,radius);
        vec2 offset = (delta*lens+cross_axis*spin)*strength + delta*refraction;
        vec2 margin = mix(1.-SCREEN_UV,SCREEN_UV,lessThan(offset,vec2(0.)));
        vec2 limit = margin/max(abs(offset)*1.08,vec2(.0001));
        offset *= min(1.,min(limit.x,limit.y));
        vec2 sample_uv = SCREEN_UV+offset;
        vec3 glass = textureLod(scene,sample_uv,0.).rgb;
        glass.r = textureLod(scene,sample_uv+offset*.033,0.).r;
        glass.b = textureLod(scene,sample_uv-offset*.033,0.).b;
        // Keep the curl outside the empty shaft. A thin secondary line
        // and a broken specular highlight catch different sides of the lip.
        float fringe = ridge(lip+.18+.024*sin(6.*path+roll),1380.)*gleam;
        vec3 light = ice*(.12+.26*gleam)*crest;
        light += pearl*(edge*(.37+1.01*gleam)+fringe*.52);
        light += mix(sea,ice,wave)*(.45*silk+.17*ravels)*gravity;
        float inside = smoothstep(-.08,.168,lip);
        float coverage = strength*(1.-smoothstep(.44,1.21,skirt));
        alpha = max(coverage,min(1.,envelope*2.8));
        light += COLOR.rgb*crest*(.23+.49*gleam);
        vec3 tunnel = mix(glass*(1.-.45*gravity),color,inside)+light*(1.-smoothstep(.16,.23,v));
        float glint = ridge(w,310.)+.49*ridge(w+.45,252.);
        color = mix(glass,tunnel,coverage/max(.001,alpha));
        color += ice*envelope*glint*(.082+.16*gleam);
    }
    ALBEDO = color;
    ALPHA = alpha*visible;
}
