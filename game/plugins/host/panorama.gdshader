// A place's painted distance: unlit, unfogged and drawn behind everything.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_never;

uniform sampler2D painting : source_color, filter_linear_mipmap, repeat_disable;
// Time-of-day colour: white at noon, warm at sunset, deep blue at night.
uniform vec4 tint : source_color = vec4(1.0);
// The live fog colour, which the foot of the painting fades into.
uniform vec4 horizon : source_color = vec4(0.74, 0.84, 0.89, 1.0);
// The painting's own sea runs to its foot, as in the Atrium; a band here would show as a pale stripe.
uniform float horizon_band = 0.0;
uniform float repeat = 2.0;
uniform float offset = 0.0;
// The share of the painting's width that cross-fades its right end into its left, so the copies join without a seam.
uniform float join = 0.04;

void fragment() {
    float u = UV.x * repeat + offset;
    // Each copy shows the painting from `join` to its right end; the last `join` of that fades
    // into the painting's own start, so where one copy meets the next the colours already agree.
    float s = join + fract(u) * (1.0 - join);
    float k = smoothstep(1.0 - join, 1.0, s);
    // Derivatives of the unwrapped coordinate keep the mip level steady where copies meet.
    vec2 dx = vec2(dFdx(u) * (1.0 - join), dFdx(UV.y));
    vec2 dy = vec2(dFdy(u) * (1.0 - join), dFdy(UV.y));
    vec3 colour = textureGrad(painting, vec2(s, UV.y), dx, dy).rgb;
    if (k > 0.0) colour = mix(colour, textureGrad(painting, vec2(s - (1.0 - join), UV.y), dx, dy).rgb, k);
    float foot = horizon_band > 0.0 ? smoothstep(1.0 - horizon_band, 1.0, UV.y) : 0.0;
    ALBEDO = mix(colour * tint.rgb, horizon.rgb, foot);
}

void vertex() {
    POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
    // Reverse-Z: a depth just in front of the far plane, so every part of the place draws over it.
    POSITION.z = POSITION.w * 0.000001;
}
