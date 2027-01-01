shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, shadows_disabled;

#include "res://sandbox/band/scan.gdshaderinc"

void vertex() {
    height = dot(height_axis, MODEL_MATRIX * vec4(VERTEX, 1.));
    vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.);
    vec4 clip = PROJECTION_MATRIX * view;
    float pixel = 2. * clip.w / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
    if (hologram) {
        // Work in view space so resizing the whole rig leaves a readable rim.
        // Move it behind the mesh to keep knuckles, faces and frets legible.
        // Vulkan flips the vertical projection scale. The extrusion always points out.
        float width = min(abs(pixel) * 1.12, .029 * length(MODEL_MATRIX[0].xyz));
        view.xyz += normalize(MODELVIEW_NORMAL_MATRIX * NORMAL) * width * UV.x;
        view.z -= 1.6 * width;
        clip = PROJECTION_MATRIX * view;
    } else {
        clip = PROJECTION_MATRIX * MODELVIEW_MATRIX *
            vec4(VERTEX + NORMAL * clamp(pixel * .85, .002, .007) * UV.x, 1.);
    }
    POSITION = clip;
}

void fragment() {
    if (UV.x < .5 || (hologram && scan_hidden(scan_distance()))) {
        discard;
    }
    if (hologram) {
        ALBEDO = OUTPUT_IS_SRGB ? vec3(.78, 1., .98) : vec3(.61, 1.36, 1.31);
    } else {
        ALBEDO = OUTPUT_IS_SRGB ? vec3(.091, .059, .105) : vec3(.0087, .0048, .0108);
    }
}
