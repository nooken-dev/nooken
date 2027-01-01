shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, shadows_disabled;

void vertex() {
    // Keep the contour near one pixel at walking distance.
    vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.);
    float pixel = 2. * clip.w / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
    VERTEX += NORMAL * clamp(pixel * .85, .002, .007) * UV.x;
}

void fragment() {
    // Small hardware and face details carry ink in their own pigment.
    if (UV.x < .5) {
        discard;
    }
    ALBEDO = OUTPUT_IS_SRGB ? vec3(.091, .059, .105) : vec3(.0087, .0048, .0108);
}
