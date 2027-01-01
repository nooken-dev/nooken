shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, shadows_disabled;

uniform bool selected = false;
uniform float projection : hint_range(0., 1.) = 1.;
varying vec2 floor_point;

void vertex() {
    floor_point = VERTEX.xz;
}

float band(float d, float width, float pixel) {
    return 1. - smoothstep(width - pixel, width + pixel, abs(d));
}

void fragment() {
    float r = length(floor_point);
    float pixel = max(.00001, .48 * fwidth(r));
    float angle = atan(floor_point.x, floor_point.y + .00001);
    float gaps = smoothstep(-.96, -.90, cos(angle * 8. + .31));
    float near_track = band(r - 2.179, .012, pixel);
    float outer = band(r - 2.682, .009, pixel) * gaps;
    float rim = band(r - 2.731, .006, pixel);
    float seal = 1. - smoothstep(1.92, 2.19, r);
    float gold = (selected ? 1. : .48) * (near_track + outer);
    float apron = exp(-abs(r - 2.029) * 4.8);
    float pools = (.32 + .68 * pow(abs(cos(angle * 4.)), 14.)) * apron;
    float charge = smoothstep(0., .22, projection);
    vec3 shadow = vec3(.024, .016, .029);
    vec3 copper = vec3(1., .433, .113);
    float glow = (.49 * gold + .32 * pools) * (.37 + .63 * charge);
    if (selected) glow += .42 * outer + .48 * near_track;
    ALBEDO = mix(shadow, copper, clamp(2.2 * glow, 0., 1.));
    ALPHA = clamp(.61 * seal + .26 * apron + .43 * rim + glow, 0., 1.) * smoothstep(0., .11, projection);
}
