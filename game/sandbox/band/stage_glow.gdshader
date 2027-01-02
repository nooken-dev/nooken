shader_type spatial;
render_mode unshaded, blend_add, fog_disabled, shadows_disabled, depth_draw_never;

uniform float projection : hint_range(0., 1.) = 1.;

void fragment() {
    // The narrow line sits one quarter down the strip. Below it the light
    // converges toward the stage, following the drum's fluted beam.
    float y = UV.y - .25;
    float x = (UV.x * 2. - 1.) * (1. + .31 * max(y, 0.));
    float edge = 1. - smoothstep(.89, 1., abs(x));
    float core = 1. - smoothstep(.008, .034 + .5 * fwidth(y), abs(y));
    float rays = pow(abs(cos(35. * x + sin(9. * x))), 10.);
    float spill = exp(-abs(y) * 13.) * .27;
    float haze = smoothstep(0., .07, y) * (1. - smoothstep(.07, .75, y));
    ALBEDO = vec3(.25, 1., .94);
    ALPHA = edge * smoothstep(0., .32, projection) *
        (.69 * core + spill + haze * (.074 + .11 * rays));
}
