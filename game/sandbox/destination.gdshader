shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

// A double enamel ring with a small compass rose. Use screen derivatives
// to retain a fine edge even when the camera is zoomed all the way out.
void fragment() {
    vec2 p = 2. * UV - 1.;
    float r = length(p);
    float aa = max(fwidth(r), .001);
    vec2 q = abs(p);
    float tick = min(q.x, q.y);
    float diamond = q.x + q.y;
    float edge = min(abs(r - .66) - .058, abs(r - .81) - .014);
    edge = min(edge, max(abs(r - .78) - .16, tick - .035));
    edge = min(edge, diamond - .22);
    float band = 1. - smoothstep(-aa, aa, edge);
    float border = 1. - smoothstep(.023 - aa, .023 + aa, edge);
    vec3 copper = vec3(.31, .085, .003);
    vec3 gold = mix(vec3(1., .27, .003), vec3(1., .74, .09), .5 + .5 * p.y);
    float glow = .33 * (1. - smoothstep(.12, .95, r));
    ALBEDO = mix(mix(gold, copper, border), gold, band);
    ALPHA = max(border, glow);
}
