// Single-pass contact shading for Forward+ on Mesa Dozen. Reading the
// resolved depth directly avoids the driver's broken layered SSAO images.
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_normal : hint_normal_roughness_texture, filter_nearest, repeat_disable;
uniform float radius = 0.70;
uniform float strength = 1.0;

void vertex() {
    POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

vec3 view_point(vec2 uv, mat4 inverse_projection) {
    float z = textureLod(scene_depth, uv, 0.0).r;
    vec4 p = inverse_projection * vec4(uv * 2.0 - 1.0, z, 1.0);
    return p.xyz / p.w;
}

void fragment() {
    vec3 center = view_point(SCREEN_UV, INV_PROJECTION_MATRIX);
    vec3 normal = textureLod(scene_normal, SCREEN_UV, 0.0).xyz * 2.0 - 1.0;
    float visibility = 1.0 - smoothstep(17.0, 36.0, -center.z);
    float occlusion = 0.0;
    if (visibility > 0.0) {
        // A fixed golden-angle spiral avoids temporal noise on the characters
        // and small props. The kernel radius stays in world units on zoom.
        vec2 disk = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * (0.5 * radius / -center.z);
        vec2 axis = vec2(1.0, 0.0);
        const mat2 turn = mat2(vec2(-0.737369, 0.67549), vec2(-0.67549, -0.737369));
        const int taps = 20;
        for (int i = 0; i < taps; i++) {
            float t = (float(i) + 0.75) / float(taps);
            vec2 pixel = floor((SCREEN_UV + axis * disk * t * t) * VIEWPORT_SIZE) + 0.5;
            pixel = clamp(pixel, vec2(0.5), VIEWPORT_SIZE - 0.5);
            vec3 delta = view_point(pixel / VIEWPORT_SIZE, INV_PROJECTION_MATRIX) - center;
            float d2 = dot(delta, delta);
            float falloff = max(0.0, 1.0 - d2 / (radius * radius));
            float above = (dot(normal, delta) - 0.002) * inversesqrt(max(d2, 0.00001));
            occlusion += max(0.0, above - 0.10) * falloff * falloff;
            axis = turn * axis;
        }
        occlusion *= strength / float(taps);
    }
    ALBEDO = vec3(0.0);
    ALPHA = min(occlusion * visibility, 0.42);
}
