shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_draw_never;

// The closed frustum supplies the entry point for orthographic and perspective
// rays. Integrate only the light in front of the first opaque surface.
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 bounds;
uniform float projection : hint_range(0., 1.) = 1.;
varying vec3 entry;
varying mat3 view_to_local;
varying float scale;

void vertex() {
    entry = VERTEX + vec3(0., bounds.z * .5, 0.);
    view_to_local = transpose(mat3(MODELVIEW_MATRIX));
    scale = length(MODEL_MATRIX[0].xyz);
}

void fragment() {
    vec3 ray = normalize(view_to_local * -VIEW);
    float depth = texture(scene_depth, SCREEN_UV).r;
    vec4 hit = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2. - 1.,
        mix(CLIP_SPACE_FAR, 1., depth), 1.);
    float gap = (VERTEX.z - hit.z / hit.w) / max(.0001, VIEW.z * scale);
    float distance = clamp(gap, 0., 2. * bounds.y + bounds.z);
    float step_size = distance / 8.;
    float energy = 0.;
    for (int i = 0; i < 8; i++) {
        vec3 p = entry + (float(i) + .5) * step_size * ray;
        float height = p.y / bounds.z;
        float radius = mix(bounds.x, bounds.y, height);
        float density = 1. - smoothstep(.5, 1., dot(p.xz, p.xz) / (radius * radius));
        float fade = 1. - smoothstep(.04, .86, height);
        float lit = 1. - smoothstep(projection, projection + .14, height);
        energy += density * fade * lit * (.062 + .21 * exp(-height * 8.));
    }
    float angle = atan(entry.x, entry.z + .00001);
    float lines = pow(abs(cos(23. * angle + sin(6. * angle))), 10.);
    float lift = 1. - smoothstep(0., .97, entry.y / bounds.z);
    float haze = energy * step_size + (.041 + .075 * lines) * lift * projection;
    ALBEDO = vec3(.36, 1., .96);
    ALPHA = min(.55, haze) * smoothstep(0., .34, projection);
}
