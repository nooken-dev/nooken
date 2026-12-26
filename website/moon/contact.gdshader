// WebGL version of Landside's contact shading. Compatibility has no
// normal/roughness buffer, so recover the surface orientation from depth.
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;

void vertex() {
    POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

vec3 point_at(vec2 uv, mat4 projection) {
    float depth = textureLod(scene_depth, uv, 0.0).r;
    vec4 point = projection * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    return point.xyz / point.w;
}

void fragment() {
    vec3 center = point_at(SCREEN_UV, INV_PROJECTION_MATRIX);
    vec3 normal = normalize(cross(dFdx(center), dFdy(center)));
    if (normal.z < 0.0) normal = -normal;
    float occlusion = 0.0;
    float radius = .56;
    const int taps = 16;
    if (-center.z < 22.) {
        vec2 disk = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * (0.5 * radius / -center.z);
        vec2 axis = vec2(1.0, 0.0);
        const mat2 turn = mat2(vec2(-.737369, .67549), vec2(-.67549, -.737369));
        for (int i = 0; i < taps; i++) {
            float t = (float(i) + .75) / float(taps);
            vec2 pixel = floor((SCREEN_UV + axis * disk * t * t) * VIEWPORT_SIZE) + .5;
            vec3 delta = point_at(pixel / VIEWPORT_SIZE, INV_PROJECTION_MATRIX) - center;
            float d2 = dot(delta, delta);
            float falloff = max(0., 1. - d2 / (radius * radius));
            float height = (dot(normal, delta) - .002) * inversesqrt(max(d2, .00001));
            occlusion += max(0., height - .1) * falloff * falloff;
            axis = turn * axis;
        }
    }
    ALBEDO = vec3(.008, .012, .03);
    ALPHA = min(occlusion * 1.64 / float(taps), .43);
}
