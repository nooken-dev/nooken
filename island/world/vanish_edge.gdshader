shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled;

uniform float phase = 0.;
varying vec3 point;

void vertex() {
    point = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

void fragment() {
    float rim = pow(1. - abs(dot(NORMAL, VIEW)), 2.);
    float tide = .5 + .5 * sin(dot(point, vec3(5., 12., 3.)) - phase * 25.
        + sin(dot(point, vec3(3., 4., -5.)) + phase * 7.));
    float lace = pow(tide, 7.);
    float pulse = smoothstep(.02, .36, phase);
    float heat = smoothstep(.34, .63, phase);
    ALBEDO = mix(vec3(.07, .64, .95), vec3(1., .63, .2), clamp(heat + .82 * lace, 0., 1.))
        * (1. + heat * 1.9 + rim);
    ALPHA = pulse * (.08 + .47 * rim + .28 * lace + heat * .77);
}
