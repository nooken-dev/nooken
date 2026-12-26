shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never;

// A soft contact cue for the studio. UVs cover twice the footprint.
void fragment() {
    vec2 p = (UV - .5) * 2.;
    float falloff = max(0., 1. - dot(p,p));
    ALBEDO = vec3(.055, .03, .016);
    ALPHA = .21 * pow(falloff, 4.);
}
