shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;

// Little compass on the ground, with a single traveling wave on arrival.
uniform vec2 motion;
uniform bool blocked;
uniform vec3 marker_outline=vec3(0.011,0.235,0.201);
uniform vec3 blocked_outline=vec3(0.75,0.105,0.043);
uniform vec3 marker_inlay=vec3(1.45,1.35,1.01);

float paint(float distance_to_edge, float aa) {
    return 1.0 - smoothstep(-aa, aa, distance_to_edge);
}

void fragment() {
    float t = motion.x;
    float exit = motion.y;
    float pop = max(0.36, 1.0 - exp(-16.0*t) * cos(23.0*t));
    float pulse = sin(4.3*t);
    vec2 p = (UV - 0.5) * 2.0 / pop;
    float r = length(p);
    float aa = max(fwidth(r) * 0.58, 0.007);
    float rim = 0.56 + 0.023 * pulse + 0.27 * exit;
    float wave = 1.0 - exp(-3.0*t);
    float ripple = paint(abs(r - (0.29 + 0.69 * wave)) - 0.019, aa) * (1.0 - wave);
    vec3 ocean = blocked ? blocked_outline : marker_outline;
    vec3 paper = marker_inlay;
    float stroke = abs(r - rim);
    float ink = paint(stroke - 0.073, aa);
    float enamel = paint(stroke - 0.031, aa);
    vec2 q = abs(p);
    q = vec2(max(q.x,q.y), min(q.x,q.y));
    float jewel = (abs(q.x - rim) * 0.79 + q.y - 0.094);
    ink = max(ink, paint(jewel - 0.038, aa));
    enamel = max(enamel, paint(jewel, aa));
    float heart = blocked
        ? max((q.x - q.y) * 0.707 - 0.052, r - 0.295)
        : r - (0.131 + 0.014 * pulse);
    ink = max(ink, paint(heart - 0.058, aa));
    enamel = max(enamel, paint(heart, aa));
    ALBEDO = mix(ocean, paper, max(enamel,ripple));
    ALPHA = max(max(ink, ripple), 0.24 * paint(r - rim, aa))
        * (1.0 - smoothstep(0.04,1.0,exit));
}
