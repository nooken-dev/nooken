shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// One surface for the whole carving. UV.x records the finish of each part.
uniform vec4 dyes[8];
varying vec3 pigment;
varying vec3 point;
varying flat int finish;

void vertex() {
    point = VERTEX;
    finish = clamp(int(round(UV.x * 32.)), 0, 7);
    vec3 color = dyes[finish].rgb;
    if (finish == 0) {
        color = pow(color, vec3(.727));
    } else if (finish == 5 || finish == 1) {
        color = pow(color, vec3(.642));
    }
    pigment = color * COLOR.rgb;
}

float grain(vec3 p) {
    // Turn the grain at the mitres. Fade lines narrower than one pixel.
    vec2 edge = vec2(.87 - abs(p.x), min(p.y, 1.1 - p.y));
    vec3 q = (edge.x < edge.y) ? p.yxz : p;
    float phase = (q.y + .77 * q.z) * 201.;
    phase += 1.6 * sin(q.x * 10.2 + .034 * phase) + .82 * sin(q.x * 22.1 - .097 * phase);
    float detail = 1. - smoothstep(.75, 3.3, fwidth(phase));
    float lines = sin(phase) * .052 + cos(.422 * phase) * .055 - .108 * smoothstep(.868, 1., cos(phase * 1.74));
    float seam = edge.x - edge.y;
    return 1.01 + lines * detail - .16 * (1. - smoothstep(.0, .0027, abs(seam))) * detail;
}

void fragment() {
    vec3 c = pigment;
    float fill = .068;
    float rough = .69;
    float spec = .249;
    float metal = 0.;
    if (finish == 0) {
        c *= grain(point);
        rough = .475;
        spec = .314;
    } else if (finish == 1 || finish == 4) {
        rough = finish == 1 ? .306 : .534;
    } else if (finish == 2 || finish == 7) {
        metal = .36;
        rough = .304;
        spec = .499;
        fill = .168;
    } else if (finish == 5) {
        vec2 threads = point.xy * 1177.;
        vec2 detail = 1. - smoothstep(vec2(.76), vec2(2.95), fwidth(threads));
        c *= 1. - dot(detail, vec2(.32 * cos(threads.x), .235 * sin(threads.y)));
        rough = .877;
    } else if (finish == 6) {
        fill = 1.32;
        rough = .217;
    }
    ALBEDO = c;
    ROUGHNESS = rough;
    SPECULAR = spec;
    METALLIC = metal;
    EMISSION = c * fill;
}
