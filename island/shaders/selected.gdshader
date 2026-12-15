shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform vec2 dimensions;
void fragment() {
    vec2 local = abs(UV - vec2(.5)) * dimensions;
    vec2 reach = .5 * dimensions - local;
    float r = min(.12, .25 * min(dimensions.x, dimensions.y));
    vec2 to_corner = r - reach;
    float d = length(max(to_corner, vec2(0.))) + min(max(to_corner.x, to_corner.y), 0.) - r;
    float aa = max(fwidth(d), .001);
    float border = 1. - smoothstep(.016 - aa, .016 + aa, abs(d + .033));
    float opacity = 1. - smoothstep(-aa, aa, d);
    ALBEDO = mix(vec3(.09,.93,.62), vec3(.82,1.,.86),border) * 1.45;
    ALPHA = (.31 + border * .6) * opacity;
}

