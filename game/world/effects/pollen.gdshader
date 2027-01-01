shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

varying float fade;
uniform float mote_scale = 1.;

void vertex() {
    float age = INSTANCE_CUSTOM.y;
    vec3 origin = MODELVIEW_MATRIX[3].xyz;
    // Never cover a close-up or leave a hard edge at birth and expiry.
    fade = smoothstep(1., 3., length(origin)) * smoothstep(0., .16, age)
        * (1. - smoothstep(.71, 1., age));
    VERTEX = origin + vec3(VERTEX.xy * length(MODEL_MATRIX[0].xyz) * mote_scale, 0.);
    MODELVIEW_MATRIX = mat4(1.);
}

void fragment() {
    float d = dot(UV - .5, UV - .5);
    ALBEDO = vec3(1., .88, .48);
    ALPHA = fade * (.66 * (1. - smoothstep(.003, .045, d)) + .21 * exp(-19. * d));
}
