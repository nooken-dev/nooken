shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_draw_never;

float shadow(vec2 p, vec2 center, vec2 size) {
    vec2 d = (p - center) / size;
    return 1. - smoothstep(.07, 1., dot(d, d));
}

void fragment() {
    vec2 p = (UV - .5) * vec2(5.2, 3.02) + vec2(0., .19);
    float opacity = .14 * shadow(p, vec2(-1.62, .41), vec2(.87, .41));
    opacity = max(opacity, .16 * shadow(p, vec2(-.47, 1.04), vec2(.83, .29)));
    opacity = max(opacity, .29 * shadow(p, vec2(-.08, -.39), vec2(1.24, .84)));
    opacity = max(opacity, .17 * shadow(p, vec2(1.27, .23), vec2(.78, .43)));
    opacity = max(opacity, .28 * shadow(p, vec2(2.01, -.62), vec2(.54, .38)));
    opacity = max(opacity, .42 * shadow(p, vec2(-2.06, .47), vec2(.19, .23)));
    opacity = max(opacity, .42 * shadow(p, vec2(-1.27, .25), vec2(.19, .23)));
    opacity = max(opacity, .44 * shadow(p, vec2(-.84, 1.14), vec2(.20, .24)));
    opacity = max(opacity, .44 * shadow(p, vec2(-.11, .83), vec2(.20, .24)));
    opacity = max(opacity, .42 * shadow(p, vec2(.81, .20), vec2(.18, .24)));
    opacity = max(opacity, .42 * shadow(p, vec2(1.70, .18), vec2(.18, .24)));
    ALBEDO = OUTPUT_IS_SRGB ? vec3(.40, .30, .42) : vec3(.133, .073, .147);
    ALPHA = opacity;
}
